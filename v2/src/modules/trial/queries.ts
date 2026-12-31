import "server-only";
import { z } from "zod";
import { getEnv } from "@/lib/env";

const settings = z.object({
  disable_signup: z.boolean(),
  external: z.object({ anonymous_users: z.boolean() }),
});

/**
 * Lit dans Supabase si les essais sans compte sont autorisés, pour ne jamais
 * montrer un bouton qui ne marcherait pas. La réponse est gardée une minute.
 */
export async function isTrialOpen() {
  const { supabaseUrl, supabaseKey } = getEnv();
  try {
    const response = await fetch(`${supabaseUrl}/auth/v1/settings`, {
      headers: { apikey: supabaseKey },
      next: { revalidate: 60 },
      signal: AbortSignal.timeout(3000),
    });
    const { disable_signup, external } = settings.parse(await response.json());
    return external.anonymous_users && !disable_signup;
  } catch (error) {
    console.error("Réglages d'inscription illisibles", error);
    return false;
  }
}
