import { expect, it } from "vitest";
import { normalizeSearch } from "@/modules/vocabulary/domain";
import { inTransaction, type TestDatabase } from "./helpers";

const NOT_FOUND = "P0002";
const INVALID = "22023";
const DUPLICATE = "23505";

async function wordId(db: TestDatabase, lemma: string) {
  const [word] = await db.query<{ id: string }>(
    "select id from vocabulary_words where lemma = $1 and owner_id is null limit 1",
    [lemma],
  );
  return word.id;
}
const newWordsToday = async (db: TestDatabase, user: string) =>
  (await db.query<{ new_words: number }>("select new_words from daily_activity where user_id = $1", [user]))[0]?.new_words;

const savePersonal = `select save_personal_word(lemma => $1, word_class => 'noun', translation => $2,
  example_en => $3, example_fr => $4, target => $5) as id`;

it("publie tout le contenu livré, avec une fréquence sourcée pour chaque mot simple", () =>
  inTransaction(async (db) => {
    const [totals] = await db.query<{ words: number; drafts: number; unsourced: number }>(
      `select count(*)::integer as words,
         count(*) filter (where status <> 'published')::integer as drafts,
         count(*) filter (where kind = 'word' and not exists (
           select 1 from vocabulary_frequencies f where f.word_id = w.id))::integer as unsourced
       from vocabulary_words w where owner_id is null`,
    );
    expect(totals.words).toBeGreaterThan(100);
    expect(totals).toMatchObject({ drafts: 0, unsourced: 0 });
  }));

it("cherche avec la même règle que l'application", () =>
  inTransaction(async (db) => {
    for (const text of ["Œuvre d’École", "ÇA VA ? Où", "naïf, Noël, aiguë", "Hôtel"]) {
      const [row] = await db.query<{ value: string }>("select private.normalize_search($1) as value", [text]);
      expect(row.value).toBe(normalizeSearch(text));
    }
  }));

it("suit un mot, sans gonfler le compteur du jour", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const [go, eat] = [await wordId(db, "go"), await wordId(db, "eat")];
    await db.as(alice, async () => {
      for (const word of [go, go, eat]) await db.query("select start_word($1)", [word]);
    });
    expect(await newWordsToday(db, alice)).toBe(2);
    await db.as(alice, async () => {
      await db.query("select stop_word($1)", [eat]);
      await db.query("select start_word($1)", [eat]);
      await db.query("select stop_word($1)", [eat]);
      const followed = await db.query("select lemma from vocabulary_catalog where learning_status is not null");
      expect(followed).toEqual([{ lemma: "go" }]);
    });
    expect(await newWordsToday(db, alice)).toBe(1);
    const others = await db.as(bob, () =>
      db.query("select lemma from vocabulary_catalog where learning_status is not null"),
    );
    expect(others).toEqual([]);
  }));

it("met de côté un mot déjà révisé, sans perdre son historique", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const word = await wordId(db, "go");
    const status = async () =>
      (await db.query<{ status: string }>("select status from user_vocabulary where user_id = $1", [user]))[0].status;
    await db.as(user, () => db.query("select start_word($1)", [word]));
    await db.query(
      `insert into review_history (user_id, user_vocabulary_id, client_operation_id, rating, exercise_type, due_after, reviewed_at)
       select user_id, id, gen_random_uuid(), 'good', 'recall', now(), now() from user_vocabulary where user_id = $1`,
      [user],
    );
    await db.as(user, () => db.query("select stop_word($1)", [word]));
    expect(await status()).toBe("suspended");
    await db.as(user, () => db.query("select start_word($1)", [word]));
    expect(await status()).toBe("learning");
  }));

it("garde les mots personnels privés et modifiables par leur seul auteur", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const [{ id }] = await db.as(alice, () =>
      db.query<{ id: string }>(savePersonal, ["billabong", "mare", "A billabong.", "Une mare.", null]),
    );
    await db.as(alice, async () => {
      expect(await db.query("select lemma, is_personal, learning_status from vocabulary_catalog where id = $1", [id])).toEqual([
        { lemma: "billabong", is_personal: true, learning_status: "learning" },
      ]);
      expect(await db.errorOf(savePersonal, ["Billabong", "mare", null, null, null])).toBe(DUPLICATE);
      await db.query(savePersonal, ["billabongs", "mares", null, null, id]);
      expect(await db.query("select translation_fr from vocabulary_senses where word_id = $1", [id])).toEqual([
        { translation_fr: "mares" },
      ]);
    });
    await db.as(bob, async () => {
      expect(await db.query("select id from vocabulary_catalog where id = $1", [id])).toEqual([]);
      expect(await db.errorOf("select start_word($1)", [id])).toBe(NOT_FOUND);
      expect(await db.errorOf(savePersonal, ["x", "y", null, null, id])).toBe(NOT_FOUND);
      expect(await db.errorOf("select delete_personal_word($1)", [id])).toBe(NOT_FOUND);
    });
    const shared = await wordId(db, "go");
    await db.as(alice, async () => {
      expect(await db.errorOf("select delete_personal_word($1)", [shared])).toBe(NOT_FOUND);
      expect(await db.errorOf(savePersonal, ["x", "y", null, null, shared])).toBe(NOT_FOUND);
      expect(await db.errorOf(savePersonal, ["x".repeat(81), "y", null, null, null])).toBe(INVALID);
      expect(await db.errorOf(savePersonal, ["x", "y", "Example.", null, null])).toBe(INVALID);
      await db.query("select delete_personal_word($1)", [id]);
    });
    expect(await db.query("select id from user_vocabulary where user_id = $1", [alice])).toEqual([]);
  }));

it("réserve l'import du contenu à l'administration de la base", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await db.as(user, async () => {
      expect(await db.errorOf("select private.import_vocabulary('[]', '[]', '[]')")).toBe("42501");
      expect(await db.errorOf("select private.import_placement_questions('[]')")).toBe("42501");
    });
  }));
