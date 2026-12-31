import { GOALS, type GoalKind, type GoalTargets } from "@/modules/goals/options";

export const CEFR_LEVELS = ["A1", "A2", "B1", "B2", "C1", "C2"] as const;
export type CefrLevel = (typeof CEFR_LEVELS)[number];

export const SKILLS = [
  { value: "vocabulary", label: "Vocabulaire" },
  { value: "grammar", label: "Grammaire" },
  { value: "listening", label: "Compréhension orale" },
  { value: "reading", label: "Compréhension écrite" },
  { value: "speaking", label: "Expression orale" },
  { value: "writing", label: "Expression écrite" },
] as const;
export type Skill = (typeof SKILLS)[number]["value"];
export type SkillLevels = Partial<Record<Skill, CefrLevel>>;

export type DayActivity = {
  day: string;
  study_seconds: number;
  new_words: number;
  review_sessions: number;
  conversation_seconds: number;
  reading_seconds: number;
  grammar_seconds: number;
};

const doneToday: Record<GoalKind, (activity: DayActivity) => number> = {
  new_words: (a) => a.new_words,
  review_sessions: (a) => a.review_sessions,
  conversation_minutes: (a) => Math.floor(a.conversation_seconds / 60),
  reading_minutes: (a) => Math.floor(a.reading_seconds / 60),
  grammar_minutes: (a) => Math.floor(a.grammar_seconds / 60),
};

/** Avancement du jour pour chaque objectif choisi. */
export function goalProgress(targets: GoalTargets, today: DayActivity | undefined) {
  return GOALS.flatMap((goal) => {
    const target = targets[goal.kind];
    if (!target) return [];
    const done = today ? doneToday[goal.kind](today) : 0;
    return [{ kind: goal.kind, label: goal.label, unit: goal.unit, target, done }];
  });
}

/** Ajoute des jours à une date AAAA-MM-JJ, sans dépendre du fuseau du serveur. */
export function addDays(day: string, amount: number) {
  const date = new Date(`${day}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + amount);
  return date.toISOString().slice(0, 10);
}

/** Les sept derniers jours, y compris ceux sans activité. */
export function lastSevenDays(today: string, activity: DayActivity[]) {
  return Array.from({ length: 7 }, (_, index) => {
    const day = addDays(today, index - 6);
    const seconds = activity.find((entry) => entry.day === day)?.study_seconds ?? 0;
    return { day, minutes: Math.round(seconds / 60) };
  });
}

/** Niveau général : la médiane basse des six compétences, une fois toutes évaluées. */
export function overallLevel(levels: SkillLevels): CefrLevel | null {
  const indexes = SKILLS.flatMap(({ value }) => {
    const level = levels[value];
    return level ? [CEFR_LEVELS.indexOf(level)] : [];
  });
  if (indexes.length < SKILLS.length) return null;
  indexes.sort((a, b) => a - b);
  return CEFR_LEVELS[indexes[Math.floor((indexes.length - 1) / 2)]];
}

export function formatDuration(seconds: number) {
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes} min`;
  const rest = minutes % 60;
  const hours = Math.floor(minutes / 60);
  return rest ? `${hours} h ${String(rest).padStart(2, "0")}` : `${hours} h`;
}
