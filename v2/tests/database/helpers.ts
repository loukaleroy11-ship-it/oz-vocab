import { randomUUID } from "node:crypto";
import pg from "pg";

const connectionString =
  process.env.TEST_DATABASE_URL ?? "postgresql://postgres:postgres@127.0.0.1:54322/postgres";

// Ces tests créent et effacent des comptes : jamais sur une base en ligne.
if (!["127.0.0.1", "localhost"].includes(new URL(connectionString).hostname)) {
  throw new Error("Les tests de base de données ne tournent que sur une base locale.");
}

/** Chaque test s'exécute dans une transaction annulée à la fin. */
export async function inTransaction(run: (db: TestDatabase) => Promise<void>) {
  const client = new pg.Client({ connectionString });
  await client.connect();
  try {
    await client.query("begin");
    await run(new TestDatabase(client));
  } finally {
    await client.query("rollback");
    await client.end();
  }
}

export class TestDatabase {
  constructor(private client: pg.Client) {}

  async query<Row extends pg.QueryResultRow>(sql: string, values: unknown[] = []) {
    return (await this.client.query<Row>(sql, values)).rows;
  }

  async createUser() {
    const id = randomUUID();
    await this.query(
      `insert into auth.users (id, aud, role, email) values ($1, 'authenticated', 'authenticated', $2)`,
      [id, `${id}@example.com`],
    );
    return id;
  }

  /** Exécute avec les droits d'un visiteur (null) ou d'un utilisateur connecté. */
  async as<T>(userId: string | null, run: () => Promise<T>): Promise<T> {
    const role = userId ? "authenticated" : "anon";
    const claims = userId ? { sub: userId, role } : { role };
    await this.query("select set_config('request.jwt.claims', $1, true)", [JSON.stringify(claims)]);
    await this.query("select set_config('request.jwt.claim.sub', $1, true)", [userId ?? ""]);
    await this.query(`set local role ${role}`);
    try {
      return await run();
    } finally {
      await this.query("reset role");
      await this.query("select set_config('request.jwt.claims', '', true)");
      await this.query("select set_config('request.jwt.claim.sub', '', true)");
    }
  }

  /** Renvoie le code d'erreur PostgreSQL, ou null si la requête passe. */
  async errorOf(sql: string, values: unknown[] = []): Promise<string | null> {
    await this.query("savepoint attempt");
    try {
      await this.client.query(sql, values);
      await this.client.query("set constraints all immediate");
      await this.query("release savepoint attempt");
      return null;
    } catch (error) {
      await this.query("rollback to savepoint attempt");
      return (error as pg.DatabaseError).code ?? "unknown";
    } finally {
      await this.query("set constraints all deferred");
    }
  }
}
