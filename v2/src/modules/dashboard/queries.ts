import "server-only";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { addDays, CEFR_LEVELS, SKILLS, type Skill, type SkillLevels } from "./domain";

const statisticsRow = z.object({
  today: z.string(),
  words_learning: z.number(),
  words_acquired: z.number(),
  words_due: z.number(),
  total_sessions: z.number(),
  total_study_seconds: z.number(),
  current_streak: z.number(),
});

const activityRows = z.array(
  z.object({
    day: z.string(),
    study_seconds: z.number(),
    new_words: z.number(),
    review_sessions: z.number(),
    conversation_seconds: z.number(),
    reading_seconds: z.number(),
    grammar_seconds: z.number(),
  }),
);

const skillNames = SKILLS.map((skill) => skill.value) as [Skill, ...Skill[]];
const assessmentRow = z.object({ skill: z.enum(skillNames), cefr_level: z.enum(CEFR_LEVELS) });

/** Tout ce qu'affiche le tableau de bord, lu dans la base. */
export async function getDashboard() {
  const user = await requireUser();
  const supabase = await createClient();

  const statistics = await supabase
    .from("user_statistics")
    .select("*")
    .eq("user_id", user.id)
    .single();
  if (statistics.error) throw new Error(`Statistiques illisibles : ${statistics.error.message}`);
  const stats = statisticsRow.parse(statistics.data);

  const [activity, ...assessments] = await Promise.all([
    supabase
      .from("daily_activity")
      .select(
        "day, study_seconds, new_words, review_sessions, conversation_seconds, reading_seconds, grammar_seconds",
      )
      .eq("user_id", user.id)
      .gte("day", addDays(stats.today, -6)),
    ...skillNames.map((skill) =>
      supabase
        .from("skill_assessments")
        .select("skill, cefr_level")
        .eq("user_id", user.id)
        .eq("skill", skill)
        .order("assessed_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
    ),
  ]);
  if (activity.error) throw new Error(`Activité illisible : ${activity.error.message}`);

  const levels: SkillLevels = {};
  for (const { data, error } of assessments) {
    if (error) throw new Error(`Niveaux illisibles : ${error.message}`);
    if (!data) continue;
    const row = assessmentRow.parse(data);
    levels[row.skill] = row.cefr_level;
  }

  return { stats, levels, activity: activityRows.parse(activity.data) };
}
