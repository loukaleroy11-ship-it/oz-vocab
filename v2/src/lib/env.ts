import { z } from "zod";

const schema = z.object({
  supabaseUrl: z.url(),
  supabaseKey: z.string().min(20),
});

// Next.js remplace process.env.NEXT_PUBLIC_* à la compilation : les noms doivent
// être écrits en entier.
const parsed = schema.safeParse({
  supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL,
  supabaseKey: process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
});

export const isConfigured = parsed.success;

export function getEnv() {
  if (!parsed.success) {
    throw new Error(
      "Supabase n'est pas configuré : renseigne NEXT_PUBLIC_SUPABASE_URL et NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY.",
    );
  }
  return parsed.data;
}
