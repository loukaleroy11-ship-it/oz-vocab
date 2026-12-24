import "server-only";
import { redirect } from "next/navigation";
import { cache } from "react";
import { createClient } from "@/lib/supabase/server";

/** isTrial : la personne essaie le site sans compte. */
export type SessionUser = { id: string; email: string; isTrial: boolean };

/** Vérifie la signature de la session et renvoie l'utilisateur, ou null. */
export const getSessionUser = cache(async (): Promise<SessionUser | null> => {
  const supabase = await createClient();
  const { data } = await supabase.auth.getClaims();
  if (!data?.claims) return null;
  return {
    id: data.claims.sub,
    email: String(data.claims.email ?? ""),
    isTrial: data.claims.is_anonymous === true,
  };
});

export async function requireUser(): Promise<SessionUser> {
  return (await getSessionUser()) ?? redirect("/login");
}
