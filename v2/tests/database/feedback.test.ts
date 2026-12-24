import { expect, it } from "vitest";
import { inTransaction } from "./helpers";

const FORBIDDEN = "42501";
const SEND = "select send_feedback($1, $2, '/vocabulary', 'Test')";

it("réserve la lecture de tous les avis à l'administration", () =>
  inTransaction(async (db) => {
    const [alice, bob, editor, admin] = [
      await db.createUser(),
      await db.createUser(),
      await db.createUser(),
      await db.createUser(),
    ];
    await db.query("insert into user_roles (user_id, role) values ($1, 'editor'), ($2, 'admin')", [editor, admin]);
    await db.as(alice, () => db.query(SEND, ["bug", "  Le son ne marche pas  "]));
    await db.as(bob, () => db.query(SEND, ["idea", "Un mode nuit"]));

    const own = await db.as(alice, () => db.query("select user_id, message from user_feedback"));
    expect(own).toEqual([{ user_id: alice, message: "Le son ne marche pas" }]);
    for (const user of [alice, editor]) {
      await db.as(user, async () => {
        expect(await db.errorOf("select * from list_feedback()")).toBe(FORBIDDEN);
      });
    }
    const all = await db.as(admin, () => db.query<{ message: string }>("select message from list_feedback()"));
    expect(all.map(({ message }) => message)).toEqual(expect.arrayContaining(["Le son ne marche pas", "Un mode nuit"]));
  }));

it("refuse un avis vide, un sujet inconnu, un visiteur et plus de 20 avis par jour", () =>
  inTransaction(async (db) => {
    const alice = await db.createUser();
    await db.as(null, async () => {
      expect(await db.errorOf(SEND, ["bug", "Bonjour"])).toBe(FORBIDDEN);
    });
    await db.as(alice, async () => {
      expect(await db.errorOf(SEND, ["bug", "   "])).toBe("23514");
      expect(await db.errorOf(SEND, ["spam", "Bonjour"])).toBe("23514");
      for (let sent = 0; sent < 20; sent++) await db.query(SEND, ["other", `Avis ${sent}`]);
      expect(await db.errorOf(SEND, ["other", "Un de trop"])).toBe("54000");
    });
  }));
