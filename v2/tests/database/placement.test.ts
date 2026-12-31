import { expect, it } from "vitest";
import { inTransaction, type TestDatabase } from "./helpers";

const LEVELS = ["A1", "A2", "B1", "B2", "C1"];
type Question = { id: string; skill: string; answered: number; total: number };

const current = async (db: TestDatabase) =>
  (await db.query<Question>("select id, skill, answered, total from current_placement_question()"))[0];

/** Passe le test. `knows` dit si la personne simulée réussit une question de ce niveau. */
async function takeTest(db: TestDatabase, user: string, knows: (level: number, skill: string) => boolean) {
  await db.as(user, () => db.query("select start_placement_test()"));
  const asked: string[] = [];
  for (;;) {
    const question = await db.as(user, () => current(db));
    const [{ level, correct }] = await db.query<{ level: string; correct: number }>(
      `select cefr_level as level, (answer_key ->> 'correct')::integer as correct
       from placement_test_questions where id = $1`,
      [question.id],
    );
    asked.push(question.id);
    const choice = knows(LEVELS.indexOf(level), question.skill) ? correct : null;
    const [{ done }] = await db.as(user, () =>
      db.query<{ done: boolean }>("select answer_placement_question($1, $2) as done", [question.id, choice]),
    );
    if (done) return asked;
  }
}

async function levelsOf(db: TestDatabase, user: string) {
  const rows = await db.query<{ skill: string; cefr_level: string }>(
    "select skill, cefr_level from skill_assessments where user_id = $1",
    [user],
  );
  return Object.fromEntries(rows.map((row) => [row.skill, row.cefr_level]));
}

it("trouve le niveau de personnes simulées, de A1 à C1", () =>
  inTransaction(async (db) => {
    for (const [index, level] of LEVELS.entries()) {
      const user = await db.createUser();
      const asked = await takeTest(db, user, (question) => question <= index);
      expect(asked).toHaveLength(19);
      expect(new Set(asked).size).toBe(19);
      expect(await levelsOf(db, user), level).toEqual({ vocabulary: level, grammar: level, reading: level });
    }
    const beginner = await db.createUser();
    await takeTest(db, beginner, () => false);
    expect(await levelsOf(db, beginner)).toEqual({ vocabulary: "A1", grammar: "A1", reading: "A1" });
  }));

it("évalue chaque compétence séparément et garde la preuve", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await takeTest(db, user, (level, skill) => level <= (skill === "grammar" ? 1 : 3));
    expect(await levelsOf(db, user)).toEqual({ vocabulary: "B2", grammar: "A2", reading: "B2" });
    const [{ evidence }] = await db.query<{ evidence: { answered: number; correct: number } }>(
      "select evidence from skill_assessments where user_id = $1 and skill = 'grammar'",
      [user],
    );
    expect(evidence.answered).toBe(7);
    expect(evidence.correct).toBeLessThan(7);
  }));

it("reprend où on s'est arrêté, compte une seule fois une réponse répétée et refuse une autre question", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    await db.as(alice, async () => {
      expect(await current(db)).toBeUndefined();
      await db.query("select start_placement_test()");
      await db.query("select start_placement_test()");
      const first = await current(db);
      expect(first).toMatchObject({ answered: 0, total: 19 });
      expect(await current(db)).toEqual(first);
      for (let attempt = 0; attempt < 2; attempt++) {
        await db.query("select answer_placement_question($1, 0)", [first.id]);
      }
      const second = await current(db);
      expect(second.answered).toBe(1);
      const other = await db.query<{ id: string }>(
        "select id from placement_test_questions where id not in ($1, $2) limit 1",
        [first.id, second.id],
      );
      expect(await db.errorOf("select answer_placement_question($1, 0)", [other[0].id])).toBe("22023");
    });
    await db.as(bob, async () => expect(await current(db)).toBeUndefined());
  }));
