import { randomUUID } from "node:crypto";
import { expect, it } from "vitest";
import { inTransaction, type TestDatabase } from "./helpers";

const INVALID = "22023";
const UNAVAILABLE = "P0002";
type Rating = "again" | "hard" | "good" | "easy";
type Item = { id: string; lemma: string; step: number; others: Array<{ translation: string }>; intervals: Record<Rating, number> };
type Session = { id: string; total: number; items: Item[] };
type State = {
  phase: string; step: number; stability: number; difficulty: number;
  interval_days: number; is_lapse: boolean; acquired: boolean;
};

const fresh = { phase: "initial", step: 0, stability: null, difficulty: null };

async function review(db: TestDatabase, state: typeof fresh | State, elapsed: number, rating: Rating) {
  const [row] = await db.query<State>("select * from private.next_review($1, $2::smallint, $3, $4, $5, $6)", [
    state.phase, state.step, state.stability, state.difficulty, elapsed, rating,
  ]);
  return row;
}

const start = async (db: TestDatabase) =>
  (await db.query<{ id: string | null }>("select start_review_session() as id"))[0].id;
const current = async (db: TestDatabase) =>
  (await db.query<{ session: Session | null }>("select current_review_session() as session"))[0].session;
const overview = async (db: TestDatabase) =>
  (await db.query<{ o: { due: number; new: number; open_remaining: number; upcoming: Array<{ count: number }> } }>(
    "select review_overview() as o",
  ))[0].o;

const SUBMIT = "select submit_review($1, $2, $3, $4, $5, $6, $7) as done";
const answer = (session: string, word: string, rating: Rating, correct: boolean | null = true, operation = randomUUID()) =>
  [session, word, rating, "choose_translation", correct, 5000, operation];
const submit = async (db: TestDatabase, values: unknown[]) =>
  (await db.query<{ done: boolean }>(SUBMIT, values))[0].done;

/** Fait comme si tout s'était passé « days » jours plus tôt. */
const goBack = (db: TestDatabase, user: string, days: number) =>
  db.query(
    `update review_schedule set due_at = due_at - make_interval(days => $2),
       last_reviewed_at = last_reviewed_at - make_interval(days => $2) where user_id = $1`,
    [user, days],
  );

it("suit le parcours des jours 1, 3, 7 et 21, puis passe à l'intervalle adaptatif", () =>
  inTransaction(async (db) => {
    let state = await review(db, fresh, 0, "good");
    const days = [1, 1 + state.interval_days];
    for (let i = 0; i < 2; i++) {
      state = await review(db, state, state.interval_days, "good");
      days.push(days.at(-1)! + state.interval_days);
      expect(state).toMatchObject({ phase: "initial", acquired: false });
    }
    expect(days).toEqual([1, 3, 7, 21]);
    state = await review(db, state, 14, "good");
    expect(state).toMatchObject({ phase: "adaptive", acquired: true });
    expect(state.interval_days).toBeGreaterThanOrEqual(21);
  }));

it("adapte l'intervalle à la réponse", () =>
  inTransaction(async (db) => {
    const learned = await review(db, fresh, 0, "good");
    const again = await review(db, learned, 2, "again");
    const hard = await review(db, learned, 2, "hard");
    const good = await review(db, learned, 2, "good");
    const easy = await review(db, learned, 2, "easy");
    expect([again, hard, good, easy].map((state) => state.interval_days)).toEqual([1, 1, 4, 18]);
    expect(again).toMatchObject({ step: 0, is_lapse: true });
    expect(hard).toMatchObject({ step: 1, is_lapse: false });

    // Un mot acquis puis oublié ne l'est plus, et revient dès le lendemain.
    const known = { ...good, phase: "adaptive", step: 3, stability: 60, difficulty: 5 };
    const forgotten = await review(db, known, 60, "again");
    expect(forgotten).toMatchObject({ phase: "relearning", interval_days: 1, acquired: false, is_lapse: true });
    expect(forgotten.stability).toBeLessThan(10);
    expect(await review(db, forgotten, 1, "good")).toMatchObject({ phase: "adaptive", acquired: false });
    expect((await review(db, { ...known, stability: 5000 }, 300, "easy")).interval_days).toBe(365);
  }));

it("donne les mêmes résultats que la bibliothèque de référence py-fsrs 6", () =>
  inTransaction(async (db) => {
    const reference: Array<[Rating, number, number, number]> = [
      ["good", 0, 2.3065, 2.1181],
      ["good", 2, 10.9643, 2.1112],
      ["hard", 4, 20.5136, 4.7483],
      ["easy", 14, 79.3572, 2.9786],
      ["again", 40, 3.3212, 7.6774],
      ["good", 1, 5.1784, 7.6649],
      ["good", 9, 15.4116, 7.6525],
    ];
    let memory: { stability: number | null; difficulty: number | null } = { stability: null, difficulty: null };
    for (const [rating, elapsed, stability, difficulty] of reference) {
      [memory] = await db.query<{ stability: number; difficulty: number }>(
        `select m.* from private.review_settings s, private.fsrs_memory($1, $2, $3, $4, s.fsrs_weights) m`,
        [memory.stability, memory.difficulty, elapsed, rating],
      );
      expect(memory.stability).toBeCloseTo(stability, 3);
      expect(memory.difficulty).toBeCloseTo(difficulty, 3);
    }
  }));

it("prépare une session, la reprend, puis enregistre le bilan", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const [eat] = await db.query<{ id: string }>("select id from vocabulary_words where lemma = 'eat'");
    await db.as(user, async () => {
      await db.query("select start_word($1)", [eat.id]);
      expect(await overview(db)).toMatchObject({ due: 0, new: 10, open_remaining: 0 });
      const id = (await start(db))!;
      const session = (await current(db))!;
      expect(session).toMatchObject({ id, total: 10 });
      expect(session.items.map((item) => item.lemma)).toContain("eat");
      for (const item of session.items) {
        expect(item.others, item.lemma).toHaveLength(3);
        expect(item.intervals).toEqual({ again: 1, hard: 1, good: 2, easy: 6 });
      }

      const [first, ...rest] = session.items;
      const values = answer(id, first.id, "again", false);
      expect(await submit(db, values)).toBe(false);
      // Le même envoi, reçu deux fois, puis une seconde réponse au même mot.
      expect(await submit(db, values)).toBe(false);
      await submit(db, answer(id, first.id, "easy"));
      expect(await start(db)).toBe(id);
      expect((await current(db))!.items).toHaveLength(9);

      const done = [];
      for (const item of rest) done.push(await submit(db, answer(id, item.id, "good")));
      expect(done).toEqual([...Array(8).fill(false), true]);
      expect(await current(db)).toBeNull();
      // L'objectif du jour est atteint et rien n'est à revoir avant demain.
      expect(await overview(db)).toMatchObject({ due: 0, new: 0, open_remaining: 0 });
      expect(await start(db)).toBeNull();
      expect((await overview(db)).upcoming.map((day) => day.count)).toEqual([0, 1, 9, 0, 0, 0, 0]);
    });
    expect(await db.query("select duration_seconds from review_sessions where user_id = $1", [user])).toEqual([
      { duration_seconds: 50 },
    ]);
    expect(
      await db.query("select new_words, reviews, sessions, review_sessions, study_seconds from daily_activity where user_id = $1", [user]),
    ).toEqual([{ new_words: 10, reviews: 10, sessions: 1, review_sessions: 1, study_seconds: 50 }]);
  }));

it("limite la session à 20 mots et commence par les révisions en retard", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await db.query(
      `with followed as (
         insert into user_vocabulary (user_id, word_id)
         select $1, id from vocabulary_words where owner_id is null order by learning_rank limit 25 returning id
       )
       insert into review_schedule (user_vocabulary_id, user_id, initial_step, stability, difficulty, due_at, last_reviewed_at, algorithm)
       select id, $1, 1, 3, 5, now() - make_interval(days => (row_number() over ())::integer - 1),
         now() - make_interval(days => (row_number() over ())::integer + 9), 'test' from followed`,
      [user],
    );
    await db.as(user, async () => {
      expect(await overview(db)).toMatchObject({ due: 25, new: 0 });
      await start(db);
      const { items } = (await current(db))!;
      expect(items).toHaveLength(20);
      const [late] = await db.query<{ kept: number }>(
        `select count(*)::integer as kept from review_schedule
         where user_vocabulary_id = any ($1) and due_at < now() - interval '10 days'`,
        [items.map((item) => item.id)],
      );
      expect(late.kept).toBeGreaterThanOrEqual(13);
    });
  }));

it("fait passer un mot en acquis, puis de nouveau en cours s'il est oublié", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await db.query("insert into learning_goals (user_id, kind, target) values ($1, 'new_words', 1)", [user]);
    const play = async (rating: Rating) =>
      db.as(user, async () => {
        const id = (await start(db))!;
        const { items } = (await current(db))!;
        expect(items).toHaveLength(1);
        await submit(db, answer(id, items[0].id, rating, rating !== "again"));
        return items[0].id;
      });
    const word = await play("good");
    const status = async () =>
      (await db.query<{ status: string }>("select status from user_vocabulary where id = $1", [word]))[0].status;
    for (const wait of [2, 4, 14]) {
      expect(await status()).toBe("learning");
      await goBack(db, user, wait);
      expect(await play("good")).toBe(word);
    }
    expect(await status()).toBe("acquired");
    await goBack(db, user, 100);
    await play("again");
    expect(await status()).toBe("learning");
    expect(await db.query("select phase, repetitions, lapses from review_schedule where user_id = $1", [user])).toEqual([
      { phase: "relearning", repetitions: 5, lapses: 1 },
    ]);
  }));

it("refuse les réponses incohérentes et la session d'un autre", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const { id, items } = await db.as(alice, async () => {
      await start(db);
      return (await current(db))!;
    });
    await db.as(bob, async () => {
      expect(await current(db)).toBeNull();
      expect(await db.errorOf(SUBMIT, answer(id, items[0].id, "good"))).toBe(INVALID);
    });
    await db.as(alice, async () => {
      expect(await db.errorOf(SUBMIT, answer(id, items[0].id, "easy", false))).toBe(INVALID);
      expect(await db.errorOf(SUBMIT, answer(id, randomUUID(), "good"))).toBe(INVALID);
      // Un mot retiré de la liste quitte aussi la session.
      const [{ word_id }] = await db.query<{ word_id: string }>("select word_id from user_vocabulary where id = $1", [items[0].id]);
      await submit(db, answer(id, items[0].id, "good"));
      await db.query("select stop_word($1)", [word_id]);
      await db.query("select stop_word(word_id) from user_vocabulary where id = $1", [items[1].id]);
      expect((await current(db))!.items).toHaveLength(items.length - 2);
      expect(await db.errorOf(SUBMIT, answer(id, items[1].id, "good"))).toBe(UNAVAILABLE);
    });
  }));

it("abandonne une session de la veille, sans la compter comme terminée", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const old = await db.as(user, async () => {
      const id = (await start(db))!;
      await submit(db, answer(id, (await current(db))!.items[0].id, "good"));
      return id;
    });
    await db.query("update review_sessions set started_at = now() - interval '25 hours' where id = $1", [old]);
    await db.as(user, async () => {
      const id = await start(db);
      expect(id).not.toBe(old);
      expect((await current(db))!.items).toHaveLength(9);
    });
    expect(await db.query("select sessions, reviews from daily_activity where user_id = $1", [user])).toEqual([
      { sessions: 0, reviews: 1 },
    ]);
  }));
