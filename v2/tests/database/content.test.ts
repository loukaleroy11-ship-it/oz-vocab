import { expect, it } from "vitest";
import { inTransaction, type TestDatabase } from "./helpers";

const CHECK_VIOLATION = "23514";
const DUPLICATE = "23505";

async function createCompleteWord(db: TestDatabase) {
  const [{ id: source }] = await db.query<{ id: string }>(
    "insert into vocabulary_sources (name, license) values ('Corpus de test', 'test') returning id",
  );
  const [{ id: word }] = await db.query<{ id: string }>(
    `insert into vocabulary_words (lemma, word_class, cefr_level, learning_rank)
     values ('zztest', 'noun', 'A1', 1) returning id`,
  );
  await db.query("insert into vocabulary_pronunciations (word_id, accent, ipa) values ($1, 'en-GB', 'test')", [word]);
  await db.query("insert into vocabulary_frequencies (word_id, source_id, rank) values ($1, $2, 1)", [word, source]);
  const [{ id: sense }] = await db.query<{ id: string }>(
    `insert into vocabulary_senses (word_id, translation_fr, definition_en, explanation_fr, usage_fr)
     values ($1, 'a', 'b', 'c', 'd') returning id`,
    [word],
  );
  await db.query("insert into word_associations (sense_id, kind, text_en) values ($1, 'collocation', 'x')", [sense]);
  return { word, sense };
}

it("refuse de publier une fiche incomplète", () =>
  inTransaction(async (db) => {
    const { word, sense } = await createCompleteWord(db);
    const publish = () => db.errorOf("update vocabulary_words set status = 'published' where id = $1", [word]);
    expect(await publish()).toBe(CHECK_VIOLATION);
    await db.query("insert into vocabulary_examples (sense_id, text_en, text_fr) values ($1, 'x', 'y')", [sense]);
    expect(await publish()).toBeNull();
  }));

it("refuse les doublons du catalogue, sans gêner les mots personnels", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    await createCompleteWord(db);
    const insert = "insert into vocabulary_words (lemma, word_class, cefr_level, owner_id) values ('ZZTest', 'noun', 'B1', $1)";
    expect(await db.errorOf(insert, [null])).toBe(DUPLICATE);
    expect(await db.errorOf(insert, [user])).toBeNull();
    expect(await db.errorOf(insert, [user])).toBe(DUPLICATE);
  }));

it("archive l'ancienne version à chaque modification", () =>
  inTransaction(async (db) => {
    const { word } = await createCompleteWord(db);
    await db.query("update vocabulary_words set cefr_level = 'A2' where id = $1", [word]);
    await db.query("update vocabulary_words set cefr_level = 'A2' where id = $1", [word]);
    const revisions = await db.query(
      "select version, snapshot ->> 'cefr_level' as level from content_revisions where content_id = $1",
      [word],
    );
    expect(revisions).toEqual([{ version: 1, level: "A1" }]);
    expect(await db.query("select version from vocabulary_words where id = $1", [word])).toEqual([{ version: 2 }]);
  }));

it("calcule la série de jours, encore valable si aujourd'hui n'est pas commencé", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const streak = async () =>
      (await db.query<{ current_streak: string }>("select current_streak from user_statistics where user_id = $1", [user]))[0]
        .current_streak;
    const addDay = (daysAgo: number) =>
      db.query(
        `insert into daily_activity (user_id, day, sessions)
         select id, (now() at time zone timezone)::date - $2::integer, 1 from profiles where id = $1`,
        [user, daysAgo],
      );
    expect(await streak()).toBe("0");
    await addDay(4);
    await addDay(2);
    expect(await streak()).toBe("0");
    await addDay(1);
    expect(await streak()).toBe("2");
    await addDay(0);
    expect(await streak()).toBe("3");
  }));

it("refuse un fuseau horaire inconnu", () =>
  inTransaction(async (db) => {
    const user = await db.createUser();
    const update = "update profiles set timezone = $2 where id = $1";
    expect(await db.errorOf(update, [user, "Mars/Olympus"])).toBe("22023");
    expect(await db.errorOf(update, [user, "Australia/Sydney"])).toBeNull();
  }));
