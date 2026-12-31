import { randomUUID } from "node:crypto";
import { expect, it } from "vitest";
import { PERSONAL_TABLES } from "@/modules/profile/personal-data";
import { inTransaction, type TestDatabase } from "./helpers";

const FORBIDDEN = "42501";
const personalTables = Object.keys(PERSONAL_TABLES);
const ownerColumn = (table: string) => (table === "profiles" ? "id" : "user_id");

/** Crée au moins une ligne dans chaque table personnelle. */
async function seedEverything(db: TestDatabase, user: string, word: string) {
  const [lesson] = await db.query<{ id: string }>(
    `insert into grammar_lessons (slug, title_fr, title_en, cefr_level, topic, content)
     values ($1, 'Titre', 'Title', 'A1', 'tense', '{}') returning id`,
    [randomUUID()],
  );
  await db.query(
    `with ge as (
       insert into grammar_exercises (lesson_id, type, difficulty, prompt, answer_key, explanation_fr)
       values ($2, 'choice', 1, '{}', '{}', 'x') returning id
     ), ex as (
       insert into exercises (skill, type, cefr_level, prompt) values ('reading', 'choice', 'A1', '{}') returning id
     ), q as (
       insert into placement_test_questions (skill, cefr_level, type, prompt)
       values ('grammar', 'A1', 'choice', '{}') returning id
     ), uv as (
       insert into user_vocabulary (user_id, word_id) values ($1, $3) returning id
     ), rs as (
       insert into review_sessions (user_id, planned_count) values ($1, 20) returning id
     ), pt as (
       insert into placement_tests (user_id) values ($1) returning id
     ), c as (
       insert into ai_conversations (user_id, mode) values ($1, 'writing') returning id
     ), i1 as (
       insert into review_schedule (user_vocabulary_id, user_id, due_at, algorithm)
       select id, $1, now() - interval '1 hour', 'test' from uv
     ), i2 as (
       insert into review_history (user_id, user_vocabulary_id, session_id, client_operation_id, rating, exercise_type, due_after, reviewed_at)
       select $1, uv.id, rs.id, gen_random_uuid(), 'good', 'recall', now(), now() from uv, rs
     ), i3 as (
       insert into grammar_attempts (user_id, exercise_id, client_operation_id, answer, is_correct)
       select $1, id, gen_random_uuid(), '{}', true from ge
     ), i4 as (
       insert into exercise_attempts (user_id, exercise_id, client_operation_id, answer)
       select $1, id, gen_random_uuid(), '{}' from ex
     ), i5 as (
       insert into placement_test_answers (user_id, test_id, question_id, answer)
       select $1, pt.id, q.id, '{}' from pt, q
     ), i6 as (
       insert into ai_messages (user_id, conversation_id, role, content) select $1, id, 'learner', 'Hi' from c
     )
     insert into ai_feedback (user_id, conversation_id) select $1, id from c`,
    [user, lesson.id, word],
  );
  const today = "(select (now() at time zone timezone)::date from profiles where id = $1)";
  for (const sql of [
    `insert into user_roles (user_id, role) values ($1, 'editor')`,
    `insert into learning_goals (user_id, kind, target) values ($1, 'new_words', 10)`,
    `insert into skill_assessments (user_id, skill, cefr_level, confidence, origin, evidence)
     values ($1, 'reading', 'B1', 0.8, 'practice', '{}')`,
    `insert into recurring_mistakes (user_id, code, severity) values ($1, 'past-simple', 'minor')`,
    `insert into ai_learning_context (user_id) values ($1)`,
    `insert into ai_usage (user_id, purpose, provider, model, status) values ($1, 'chat', 'x', 'y', 'succeeded')`,
    `insert into daily_activity (user_id, day, sessions, study_seconds) values ($1, ${today}, 1, 60)`,
    `insert into achievements (user_id, code) values ($1, 'first')`,
    `insert into offline_sync_queue (user_id, client_operation_id, operation, payload, client_created_at)
     values ($1, gen_random_uuid(), 'review', '{}', now())`,
    `insert into user_downloaded_content (user_id, device_id, content_type, content_id, content_version)
     values ($1, gen_random_uuid(), 'word', gen_random_uuid(), 1)`,
    `insert into user_feedback (user_id, kind, message) values ($1, 'idea', 'Un avis')`,
  ]) {
    await db.query(sql, [user]);
  }
}

async function createDraftWord(db: TestDatabase, owner: string | null = null) {
  const [word] = await db.query<{ id: string }>(
    `insert into vocabulary_words (lemma, word_class, owner_id) values ($1, 'noun', $2) returning id`,
    [`mot-${randomUUID()}`, owner],
  );
  return word.id;
}

it("active RLS sur toutes les tables publiques", () =>
  inTransaction(async (db) => {
    const open = await db.query(
      `select relname from pg_class where relnamespace = 'public'::regnamespace
       and relkind in ('r', 'p') and not relrowsecurity`,
    );
    expect(open).toEqual([]);
  }));

it("n'accorde aucun droit aux visiteurs non connectés", () =>
  inTransaction(async (db) => {
    const grants = await db.query(
      `select relname from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r', 'v')
       and has_table_privilege('anon', oid, 'select, insert, update, delete')`,
    );
    expect(grants).toEqual([]);
    const functions = await db.query(
      `select proname from pg_proc where pronamespace = 'public'::regnamespace
       and has_function_privilege('anon', oid, 'execute')`,
    );
    expect(functions).toEqual([]);
  }));

it("connaît toutes les tables personnelles (export et suppression)", () =>
  inTransaction(async (db) => {
    const tables = await db.query<{ name: string }>(
      `select c.relname as name from pg_class c join pg_attribute a on a.attrelid = c.oid
       where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attname = 'user_id'`,
    );
    expect(["profiles", ...tables.map((table) => table.name)].sort()).toEqual([...personalTables].sort());
  }));

it("isole deux utilisateurs sur chaque table personnelle", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const word = await createDraftWord(db);
    await seedEverything(db, alice, word);
    await seedEverything(db, bob, word);

    for (const table of personalTables) {
      const owners = await db.as(alice, () =>
        db.query<{ owner: string }>(`select distinct ${ownerColumn(table)} as owner from ${table}`),
      );
      expect(owners, table).toEqual([{ owner: alice }]);
    }
    const statistics = await db.as(alice, () => db.query("select * from user_statistics"));
    expect(statistics).toHaveLength(1);
    expect(statistics[0]).toMatchObject({ user_id: alice, words_due: "1", current_streak: "1" });
  }));

it("n'autorise à modifier que son profil, ses préférences et ses objectifs", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    await db.query(`insert into learning_goals (user_id, kind, target) values ($1, 'new_words', 10)`, [bob]);
    const writable = new Set(["profiles", "user_preferences", "learning_goals"]);

    await db.as(alice, async () => {
      for (const table of personalTables.filter((name) => !writable.has(name))) {
        expect(await db.errorOf(`delete from ${table}`), table).toBe(FORBIDDEN);
        expect(await db.errorOf(`insert into ${table} default values`), table).toBe(FORBIDDEN);
        expect(await db.errorOf(`update ${table} set ${ownerColumn(table)} = null`), table).toBe(FORBIDDEN);
      }
      expect(await db.query("update profiles set display_name = 'Alice' returning id")).toEqual([{ id: alice }]);
      expect(await db.query("update profiles set display_name = 'x' where id = $1 returning id", [bob])).toEqual([]);
      expect(await db.query("update user_preferences set theme = 'dark' where user_id = $1 returning user_id", [bob])).toEqual([]);
      expect(await db.query("delete from learning_goals returning kind")).toEqual([]);
      expect(
        await db.errorOf(`insert into learning_goals (user_id, kind, target) values ($1, 'grammar_minutes', 10)`, [bob]),
      ).toBe(FORBIDDEN);
      await db.query(`insert into learning_goals (user_id, kind, target) values ($1, 'new_words', 20)`, [alice]);
      expect(await db.errorOf("update learning_goals set user_id = $1", [bob])).toBe(FORBIDDEN);
    });
  }));

it("empêche un membre de gérer le contenu ou de lire les brouillons", () =>
  inTransaction(async (db) => {
    const alice = await db.createUser();
    await createDraftWord(db);
    await db.as(alice, async () => {
      expect(await db.query("select id from vocabulary_words where status <> 'published'")).toEqual([]);
      expect(await db.errorOf("insert into vocabulary_words (lemma, word_class) values ('hack', 'noun')")).toBe(FORBIDDEN);
      expect(await db.errorOf("select answer_key from placement_test_questions")).toBe(FORBIDDEN);
      expect(await db.errorOf("select prompt from placement_test_questions")).toBeNull();
    });
  }));

it("laisse un éditeur gérer le catalogue, sans voir les mots personnels", () =>
  inTransaction(async (db) => {
    const [editor, alice] = [await db.createUser(), await db.createUser()];
    await db.query("insert into user_roles (user_id, role) values ($1, 'editor')", [editor]);
    const shared = await createDraftWord(db);
    const personal = await createDraftWord(db, alice);

    const visible = await db.as(editor, () => db.query<{ id: string }>("select id from vocabulary_words"));
    expect(visible.map((word) => word.id)).toContain(shared);
    expect(visible.map((word) => word.id)).not.toContain(personal);
    const own = await db.as(alice, () => db.query("select id from vocabulary_words where status <> 'published'"));
    expect(own).toEqual([{ id: personal }]);
  }));

it("supprime le compte et toutes ses données, sans toucher aux autres", () =>
  inTransaction(async (db) => {
    const [alice, bob] = [await db.createUser(), await db.createUser()];
    const word = await createDraftWord(db);
    await seedEverything(db, alice, word);
    await seedEverything(db, bob, word);

    await db.as(null, async () => {
      expect(await db.errorOf("select delete_own_account()")).toBe(FORBIDDEN);
    });
    await db.as(alice, () => db.query("select delete_own_account()"));

    for (const table of personalTables) {
      const owners = await db.query<{ owner: string }>(
        `select distinct ${ownerColumn(table)} as owner from ${table} where ${ownerColumn(table)} in ($1, $2)`,
        [alice, bob],
      );
      expect(owners, table).toEqual([{ owner: bob }]);
    }
  }));
