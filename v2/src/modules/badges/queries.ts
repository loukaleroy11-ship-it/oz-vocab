import "server-only";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { longestStreak, rateBadges } from "./domain";

const activityRows = z.array(z.object({ day: z.string(), sessions: z.number(), study_seconds: z.number() }));
const lessonRows = z.array(z.object({ exercises: z.number(), attempted: z.number() }));

/** Les badges se calculent à chaque lecture à partir des résultats enregistrés. */
export async function getBadges() {
  const user = await requireUser();
  const supabase = await createClient();
  const [levels, words, answers, activity, lessons] = await Promise.all([
    supabase
      .from("skill_assessments")
      .select("id", { count: "exact", head: true })
      .eq("user_id", user.id)
      .eq("origin", "placement"),
    supabase
      .from("review_schedule")
      .select("user_vocabulary_id", { count: "exact", head: true })
      .eq("user_id", user.id)
      .not("last_reviewed_at", "is", null),
    supabase
      .from("review_history")
      .select("id", { count: "exact", head: true })
      .eq("user_id", user.id)
      .eq("answered_correctly", true),
    supabase.from("daily_activity").select("day, sessions, study_seconds").eq("user_id", user.id).order("day"),
    supabase.from("grammar_progress").select("exercises, attempted"),
  ]);
  for (const { error } of [levels, words, answers, activity, lessons]) {
    if (error) throw new Error(`Badges illisibles : ${error.message}`);
  }
  const days = activityRows.parse(activity.data);
  return rateBadges({
    hasLevel: (levels.count ?? 0) > 0,
    learnedWords: words.count ?? 0,
    rightAnswers: answers.count ?? 0,
    bestStreak: longestStreak(days.filter(({ sessions }) => sessions > 0).map(({ day }) => day)),
    finishedLessons: lessonRows
      .parse(lessons.data)
      .filter(({ exercises, attempted }) => exercises > 0 && attempted === exercises).length,
    studyMinutes: Math.floor(days.reduce((total, { study_seconds }) => total + study_seconds, 0) / 60),
  });
}
