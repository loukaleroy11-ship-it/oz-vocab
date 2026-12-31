import { randomUUID } from "node:crypto";
import { expect, it } from "vitest";
import { inTransaction, type TestDatabase } from "./helpers";

async function createTrial(db: TestDatabase, age = "0 days", lastVisit = age) {
  const id = randomUUID();
  await db.query(
    `insert into auth.users (id, aud, role, is_anonymous, created_at)
     values ($1, 'authenticated', 'authenticated', true, now())`,
    [id],
  );
  await db.query(
    `insert into auth.sessions (id, user_id, created_at, refreshed_at)
     values ($1, $2, now() - $3::interval, (now() - $4::interval) at time zone 'utc')`,
    [randomUUID(), id, age, lastVisit],
  );
  await db.query("update auth.users set created_at = now() - $2::interval where id = $1", [id, age]);
  return id;
}

const profilesOf = (db: TestDatabase, ids: string[]) =>
  db
    .query<{ id: string }>("select id from profiles where id = any($1)", [ids])
    .then((rows) => rows.map(({ id }) => id).sort());

it("efface les essais sans visite depuis 30 jours, et rien d'autre", () =>
  inTransaction(async (db) => {
    const abandoned = await createTrial(db, "40 days", "31 days");
    const stillUsed = await createTrial(db, "40 days", "2 days");
    const account = await db.createUser();
    await db.query("update auth.users set created_at = now() - interval '2 years' where id = $1", [account]);

    // L'ouverture d'un nouvel essai fait le ménage.
    const fresh = await createTrial(db);
    expect(await profilesOf(db, [abandoned, stillUsed, account, fresh])).toEqual(
      [stillUsed, account, fresh].sort(),
    );
  }));

it("refuse plus de 200 essais en 24 heures, sans bloquer les vraies inscriptions", () =>
  inTransaction(async (db) => {
    await db.query("delete from auth.users where is_anonymous");
    const open = `insert into auth.users (id, aud, role, is_anonymous, created_at)
      select gen_random_uuid(), 'authenticated', 'authenticated', true, now() from generate_series(1, $1)`;
    expect(await db.errorOf(open, [200])).toBeNull();
    expect(await db.errorOf(open, [1])).toBe("54000");
    await db.createUser();
  }));

it("signale les avis laissés pendant un essai", () =>
  inTransaction(async (db) => {
    const [trial, admin] = [await createTrial(db), await db.createUser()];
    await db.query("insert into user_roles (user_id, role) values ($1, 'admin')", [admin]);
    await db.query("update profiles set display_name = 'Zoé' where id = $1", [trial]);
    await db.as(trial, () => db.query("select send_feedback('idea', 'Bonne idée', '/review', 'Test')"));
    const [item] = await db.as(admin, () =>
      db.query("select author from list_feedback() where message = 'Bonne idée' and author like 'Zoé%'"),
    );
    expect(item).toEqual({ author: "Zoé (essai sans compte)" });
  }));

it("interdit de lancer le ménage depuis l'application", () =>
  inTransaction(async (db) => {
    const trial = await createTrial(db);
    for (const user of [null, trial]) {
      await db.as(user, async () => {
        expect(await db.errorOf("select private.delete_abandoned_trials()")).toBe("42501");
      });
    }
  }));
