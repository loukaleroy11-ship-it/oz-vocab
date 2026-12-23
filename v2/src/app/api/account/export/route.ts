import { NextResponse } from "next/server";
import { getSessionUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { PERSONAL_TABLES } from "@/modules/profile/personal-data";

const PAGE_SIZE = 1000;

/** Télécharge toutes les données personnelles de l'utilisateur au format JSON. */
export async function GET() {
  const user = await getSessionUser();
  if (!user) return NextResponse.json({ error: "Connexion requise" }, { status: 401 });

  const supabase = await createClient();
  const tables: Record<string, unknown[]> = {};

  async function readAll(table: string, orderBy: string, owner: string) {
    const rows: unknown[] = [];
    for (;;) {
      const { data, error } = await supabase
        .from(table)
        .select("*")
        .eq(owner, user!.id)
        .order(orderBy)
        .range(rows.length, rows.length + PAGE_SIZE - 1);
      if (error) throw error;
      rows.push(...data);
      if (data.length < PAGE_SIZE) return rows;
    }
  }

  try {
    for (const [table, orderBy] of Object.entries(PERSONAL_TABLES)) {
      tables[table] = await readAll(table, orderBy, table === "profiles" ? "id" : "user_id");
    }
    tables.personal_words = await readAll("vocabulary_words", "id", "owner_id");
  } catch (error) {
    console.error("Export des données impossible", error);
    return NextResponse.json({ error: "L'export a échoué. Réessaie." }, { status: 500 });
  }

  const body = { exported_at: new Date().toISOString(), email: user.email, ...tables };
  return new NextResponse(JSON.stringify(body, null, 2), {
    headers: {
      "content-type": "application/json; charset=utf-8",
      "content-disposition": 'attachment; filename="oz-vocab-mes-donnees.json"',
      "cache-control": "private, no-store",
    },
  });
}
