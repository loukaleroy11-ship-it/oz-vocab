"use server";

import { revalidatePath } from "next/cache";
import { invalidState, type FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { replaceGoals } from "./mutations";
import { GOALS } from "./options";
import { goalsSchema } from "./schema";

export async function updateGoals(_: FormState, formData: FormData): Promise<FormState> {
  const user = await requireUser();
  const parsed = goalsSchema.safeParse({
    dailyMinutes: formData.get("dailyMinutes"),
    ...Object.fromEntries(GOALS.map(({ kind }) => [kind, formData.get(kind) ?? undefined])),
  });
  if (!parsed.success) return invalidState(parsed.error);

  const supabase = await createClient();
  const goalsSaved = await replaceGoals(supabase, user.id, parsed.data.targets);
  const { error } = await supabase
    .from("user_preferences")
    .update({ daily_minutes: parsed.data.dailyMinutes })
    .eq("user_id", user.id);
  if (!goalsSaved || error) {
    return { status: "error", message: "L'enregistrement a échoué. Vérifie ta connexion et réessaie." };
  }

  revalidatePath("/dashboard");
  revalidatePath("/profile");
  return { status: "success", message: "Objectifs enregistrés." };
}
