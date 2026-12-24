import "server-only";
import { redirect } from "next/navigation";
import { cache } from "react";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";

const accountRow = z.object({
  display_name: z.string().nullable(),
  learning_reason: z.string().nullable(),
  interests: z.array(z.string()),
  timezone: z.string(),
  onboarded_at: z.string().nullable(),
  user_preferences: z.object({
    theme: z.enum(["system", "light", "dark"]),
    accent: z.enum(["en-GB", "en-US", "en-AU"]),
    daily_minutes: z.number(),
  }),
});

/** Profil et préférences de l'utilisateur connecté. */
export const getAccount = cache(async () => {
  const user = await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("profiles")
    .select(
      "display_name, learning_reason, interests, timezone, onboarded_at, user_preferences (theme, accent, daily_minutes)",
    )
    .eq("id", user.id)
    .maybeSingle();
  if (error) throw new Error(`Lecture du profil impossible : ${error.message}`);
  // Le compte a été supprimé depuis un autre appareil, mais la session vit encore.
  if (!data) redirect("/auth/signout");

  const row = accountRow.parse(data);
  return {
    id: user.id,
    email: user.email,
    isTrial: user.isTrial,
    displayName: row.display_name ?? "",
    learningReason: row.learning_reason ?? "",
    interests: row.interests,
    timezone: row.timezone,
    onboarded: row.onboarded_at !== null,
    theme: row.user_preferences.theme,
    accent: row.user_preferences.accent,
    dailyMinutes: row.user_preferences.daily_minutes,
  };
});

export type Account = Awaited<ReturnType<typeof getAccount>>;
