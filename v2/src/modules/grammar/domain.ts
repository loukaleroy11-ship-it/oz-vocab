import { CEFR_LEVELS, type CefrLevel } from "@/modules/dashboard/domain";

export const SECTIONS = [
  { value: "tenses", title: "Les temps prioritaires", description: "Cinq temps pour commencer. L'anglais en a d'autres, que tu verras plus tard." },
  { value: "beginner", title: "Débutant", description: "Les bases pour construire une phrase." },
  { value: "intermediate", title: "Intermédiaire", description: "Comparer, nuancer et relier tes idées." },
  { value: "advanced", title: "Avancé", description: "Des constructions plus longues et plus précises." },
] as const;
export type SectionName = (typeof SECTIONS)[number]["value"];

export type LessonProgress = {
  slug: string;
  title_fr: string;
  title_en: string;
  cefr_level: CefrLevel;
  section: SectionName;
  exercises: number;
  attempted: number;
  correct: number;
};

/** Part d'exercices réussis à partir de laquelle une leçon est acquise. */
const MASTERY = 0.8;

export const isMastered = (lesson: Pick<LessonProgress, "exercises" | "correct">) =>
  lesson.exercises > 0 && lesson.correct / lesson.exercises >= MASTERY;

/**
 * Leçon conseillée : celle déjà commencée, sinon la première non acquise du niveau de
 * l'utilisateur ou au-dessus, sinon la première non acquise. Les leçons arrivent dans l'ordre du parcours.
 */
export function suggestLesson<L extends LessonProgress>(lessons: L[], level: CefrLevel | undefined): L | undefined {
  const open = lessons.filter((lesson) => !isMastered(lesson));
  const atLevel = (lesson: L) => !level || CEFR_LEVELS.indexOf(lesson.cefr_level) >= CEFR_LEVELS.indexOf(level);
  return open.find(({ attempted }) => attempted > 0) ?? open.find(atLevel) ?? open[0];
}

export type GrammarExercise = {
  id: string;
  type: "choice" | "write" | "order";
  prompt: { instruction: string; question: string | null; options: string[]; end?: string };
  /** Sens de la phrase à remettre en ordre. */
  translation?: string;
};

export type Correction = { correct: boolean; expected: string; explanation: string };

/** Affiche une phrase à remettre en ordre avec sa majuscule. */
export const capitalize = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);
