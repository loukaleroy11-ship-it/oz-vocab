"use server";

import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { replaceGoals } from "@/modules/goals/mutations";
import { suggestGoals } from "@/modules/goals/suggest";
import { getCurrentQuestion } from "@/modules/placement/queries";
import { isDemoOpen } from "./access";

const DAILY_MINUTES = 15;
/** Garde-fou : le test de niveau est plus court que cela. */
const MAX_QUESTIONS = 60;

/** Remplit un essai tout neuf : profil, objectifs et test de niveau passé sans rien savoir, donc au niveau débutant. */
export async function prepareDemo(timezone: string): Promise<boolean> {
  const user = await requireUser();
  if (!isDemoOpen() || !user.isTrial) return false;
  const supabase = await createClient();

  if ((await supabase.rpc("start_placement_test")).error) return false;
  for (let asked = 0; asked < MAX_QUESTIONS; asked++) {
    const question = await getCurrentQuestion();
    if (!question) break;
    const { error } = await supabase.rpc("answer_placement_question", { question: question.id, choice: null });
    if (error) return false;
  }

  const preferences = await supabase
    .from("user_preferences")
    .update({ daily_minutes: DAILY_MINUTES })
    .eq("user_id", user.id);
  if (preferences.error || !(await replaceGoals(supabase, user.id, suggestGoals(DAILY_MINUTES, 0)))) return false;
  const { error } = await supabase
    .from("profiles")
    .update({
      display_name: "Démo",
      learning_reason: "travel",
      timezone: isTimeZone(timezone) ? timezone : "Europe/Paris",
      onboarded_at: new Date().toISOString(),
    })
    .eq("id", user.id);
  return !error;
}

function isTimeZone(value: string) {
  try {
    new Intl.DateTimeFormat("fr", { timeZone: value });
    return true;
  } catch {
    return false;
  }
}
