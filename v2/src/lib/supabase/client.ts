import { createBrowserClient } from "@supabase/ssr";
import { getEnv } from "@/lib/env";

/** Client utilisé dans le navigateur, avec les droits de l'utilisateur connecté. */
export function createClient() {
  const { supabaseUrl, supabaseKey } = getEnv();
  return createBrowserClient(supabaseUrl, supabaseKey);
}
