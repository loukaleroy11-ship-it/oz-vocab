"use server";

import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { invalidState, type FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { replaceGoals } from "@/modules/goals/mutations";
import { suggestGoals } from "@/modules/goals/suggest";
import { onboardingSchema, preferencesSchema, profileSchema } from "./schema";
import { THEME_COOKIE, themeCookieOptions } from "./theme";

const saveFailed: FormState = {
  status: "error",
  message: "L'enregistrement a échoué. Vérifie ta connexion et réessaie.",
};

function readProfileFields(formData: FormData) {
  return {
    displayName: formData.get("displayName"),
    learningReason: formData.get("learningReason"),
    interests: formData.getAll("interests"),
    timezone: formData.get("timezone"),
  };
}

export async function completeOnboarding(_: FormState, formData: FormData): Promise<FormState> {
  const user = await requireUser();
  const parsed = onboardingSchema.safeParse({
    ...readProfileFields(formData),
    accent: formData.get("accent"),
    dailyMinutes: formData.get("dailyMinutes"),
  });
  if (!parsed.success) return invalidState(parsed.error);
  const input = parsed.data;

  const supabase = await createClient();
  const preferences = await supabase
    .from("user_preferences")
    .update({ accent: input.accent, daily_minutes: input.dailyMinutes })
    .eq("user_id", user.id);
  const goalsSaved = await replaceGoals(supabase, user.id, suggestGoals(input.dailyMinutes, 0));
  if (preferences.error || !goalsSaved) return saveFailed;

  // Enregistré en dernier : si une étape échoue, l'accueil est simplement proposé à nouveau.
  const profile = await supabase
    .from("profiles")
    .update({
      display_name: input.displayName,
      learning_reason: input.learningReason,
      interests: input.interests,
      timezone: input.timezone,
      onboarded_at: new Date().toISOString(),
    })
    .eq("id", user.id);
  if (profile.error) return saveFailed;

  redirect("/placement");
}

export async function updateProfile(_: FormState, formData: FormData): Promise<FormState> {
  const user = await requireUser();
  const parsed = profileSchema.safeParse(readProfileFields(formData));
  if (!parsed.success) return invalidState(parsed.error);

  const supabase = await createClient();
  const { error } = await supabase
    .from("profiles")
    .update({
      display_name: parsed.data.displayName,
      learning_reason: parsed.data.learningReason,
      interests: parsed.data.interests,
      timezone: parsed.data.timezone,
    })
    .eq("id", user.id);
  if (error) return saveFailed;

  revalidatePath("/", "layout");
  return { status: "success", message: "Profil enregistré." };
}

export async function updatePreferences(_: FormState, formData: FormData): Promise<FormState> {
  const user = await requireUser();
  const parsed = preferencesSchema.safeParse({
    theme: formData.get("theme"),
    accent: formData.get("accent"),
  });
  if (!parsed.success) return invalidState(parsed.error);

  const supabase = await createClient();
  const { error } = await supabase
    .from("user_preferences")
    .update(parsed.data)
    .eq("user_id", user.id);
  if (error) return saveFailed;

  (await cookies()).set(THEME_COOKIE, parsed.data.theme, themeCookieOptions);
  revalidatePath("/", "layout");
  return { status: "success", message: "Préférences enregistrées." };
}
