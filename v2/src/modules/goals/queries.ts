import "server-only";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { GOALS, type GoalKind, type GoalTargets } from "./options";

const kinds = GOALS.map((goal) => goal.kind) as [GoalKind, ...GoalKind[]];
const rows = z.array(z.object({ kind: z.enum(kinds), target: z.number() }));

export async function getGoals(): Promise<GoalTargets> {
  const user = await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("learning_goals")
    .select("kind, target")
    .eq("user_id", user.id);
  if (error) throw new Error(`Lecture des objectifs impossible : ${error.message}`);
  return Object.fromEntries(rows.parse(data).map((row) => [row.kind, row.target]));
}
