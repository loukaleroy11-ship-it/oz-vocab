import { randomUUID } from "node:crypto";
import { expect, it } from "vitest";
import { inTransaction, type TestDatabase } from "./helpers";

type Exercise = { id: string; type: string; prompt: { question: string | null; options: string[]; end?: string } };
type Result = { correct: boolean; expected: string; explanation: string };

const series = (db: TestDatabase, lesson: string) => db.query<Exercise>("select * from grammar_series($1)", [lesson]);
const ANSWER = "select answer_grammar_exercise($1, $2, $3, 4000, $4) as result";
const answer = async (db: TestDatabase, exercise: string, text: string | null, run: string, operation = randomUUID()) =>
  (await db.query<{ result: Result }>(ANSWER, [exercise, text, run, operation]))[0].result;
const progress = async (db: TestDatabase, slug: string) =>
  (await db.query("select exercises, attempted, correct from grammar_progress where slug = $1", [slug]))[0];
const answersOf = async (db: TestDatabase) =>
  new Map(
    (await db.query<{ id: string; answers: string[] }>("select id, answer_key -> 'answers' as answers from grammar_exercises")).map(
      ({ id, answers }) => [id, answers],
    ),
  );

it("livre des exercices dont la réponse est possible", () =>
  inTransaction(async (db) => {
    const rows = await db.query<Exercise & { answers: string[]; slug: string }>(
      `select e.id, e.type, e.prompt, e.answer_key -> 'answers' as answers, l.slug
       from grammar_exercises e join grammar_lessons l on l.id = e.lesson_id where e.status = 'published'`,
    );
    expect(rows.length).toBeGreaterThan(150);
    const words = (text: string) => text.toLowerCase().replace(/[.,?!]/g, "").split(" ").sort();
    for (const { type, prompt, answers, slug } of rows) {
      if (type === "choice") expect(prompt.options, slug).toContain(answers[0]);
      if (type === "order") {
        for (const text of answers) expect(words(text), slug).toEqual(words(prompt.options.join(" ")));
        expect(prompt.options.join(" ")).not.toBe(answers[0].replace(/[.?!,]/g, ""));
      }
    }
  }));

it("cache les réponses au navigateur", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await db.as(user, async () => {
      for (const column of ["answer_key", "explanation_fr"]) {
        expect(await db.errorOf(`select ${column} from grammar_exercises`)).toBe("42501");
      }
      expect(await series(db, "past-simple")).toHaveLength(8);
      expect(await series(db, "irregular-verbs")).toHaveLength(10);
      expect(await series(db, "inconnu")).toEqual([]);
    });
  }));

it("corrige sans pénaliser les majuscules, la ponctuation ni les contractions", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const find = async (question: string) =>
      (await db.query<{ id: string }>("select id from grammar_exercises where prompt ->> 'question' = $1", [question]))[0].id;
    const drive = await find("She ___ (not / drive) to work. She takes the train.");
    const hungry = await find("J'ai faim.");
    await db.as(user, async () => {
      const cases: Array<[string, string | null, boolean]> = [
        [drive, "doesn't drive", true],
        [drive, " Does not  drive. ", true],
        [drive, "doesn’t drive", true],
        [drive, "don't drive", false],
        [drive, "", false],
        [drive, null, false],
        [hungry, "I am hungry!", true],
        [hungry, "I have hungry", false],
      ];
      for (const [exercise, text, correct] of cases) {
        expect((await answer(db, exercise, text, randomUUID())).correct, String(text)).toBe(correct);
      }
      expect(await answer(db, drive, "x", randomUUID())).toMatchObject({ expected: "doesn't drive" });
      expect(await db.errorOf(ANSWER, [randomUUID(), "x", randomUUID(), randomUUID()])).toBe("P0002");
      expect(await db.errorOf(ANSWER, [drive, "x".repeat(301), randomUUID(), randomUUID()])).toBe("22023");
    });
  }));

it("suit les résultats, repropose les erreurs et compte la série une seule fois", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const solutions = await answersOf(db);
    await db.as(alice, async () => {
      const [run, exercises] = [randomUUID(), await series(db, "to-be")];
      expect(exercises).toHaveLength(6);
      for (const [index, { id }] of exercises.entries()) {
        const operation = randomUUID();
        const text = index === 4 ? "faux" : solutions.get(id)![0];
        await answer(db, id, text, run, operation);
        await answer(db, id, text, run, operation);
      }
      expect(await progress(db, "to-be")).toEqual({ exercises: 6, attempted: 6, correct: 5 });
      await answer(db, exercises[4].id, solutions.get(exercises[4].id)![0], randomUUID());
      expect(await progress(db, "to-be")).toEqual({ exercises: 6, attempted: 6, correct: 6 });

      // Verbes irréguliers : les réussites laissent la place à la suite de la liste.
      const [first] = await series(db, "irregular-verbs");
      await answer(db, first.id, solutions.get(first.id)![0], randomUUID());
      expect((await series(db, "irregular-verbs")).map(({ id }) => id)).not.toContain(first.id);
    });
    expect(await db.query("select sessions, grammar_seconds, study_seconds from daily_activity where user_id = $1", [alice])).toEqual([
      { sessions: 1, grammar_seconds: 32, study_seconds: 32 },
    ]);
    await db.as(bob, async () => {
      expect(await progress(db, "to-be")).toEqual({ exercises: 6, attempted: 0, correct: 0 });
    });
  }));
