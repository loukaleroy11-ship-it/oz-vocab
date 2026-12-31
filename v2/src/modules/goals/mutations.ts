import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { GOALS, type GoalTargets } from "./options";

/** Enregistre les objectifs choisis, puis retire les autres. */
export async function replaceGoals(supabase: SupabaseClient, userId: string, targets: GoalTargets) {
  const rows = Object.entries(targets).map(([kind, target]) => ({ user_id: userId, kind, target }));
  if (rows.length > 0) {
    const { error } = await supabase
      .from("learning_goals")
      .upsert(rows, { onConflict: "user_id,kind" });
    if (error) return false;
  }

  const removed = GOALS.map((goal) => goal.kind).filter((kind) => !targets[kind]);
  const { error } = await supabase
    .from("learning_goals")
    .delete()
    .eq("user_id", userId)
    .in("kind", removed);
  return !error;
}
