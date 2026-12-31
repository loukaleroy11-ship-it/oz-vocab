import { CEFR_LEVELS, SKILLS, type CefrLevel, type Skill } from "@/modules/dashboard/domain";

/** Le test va jusqu'à C1 : au-delà, il ne sait pas faire la différence. */
export const HIGHEST_TESTED_LEVEL: CefrLevel = "C1";

export type PlacementResult = {
  skill: Skill;
  level: CefrLevel;
  confidence: number;
  answered: number;
  correct: number;
  missedTopics: string[];
};

const rank = (result: PlacementResult) => CEFR_LEVELS.indexOf(result.level);

export function skillLabel(skill: Skill) {
  return SKILLS.find(({ value }) => value === skill)!.label;
}

export function levelLabel(level: CefrLevel) {
  return level === HIGHEST_TESTED_LEVEL ? `${level} ou plus` : level;
}

/** Niveau d'ensemble du test : celui du milieu, pour qu'une seule compétence ne décide pas. */
export function middleLevel(results: PlacementResult[]) {
  const sorted = [...results].sort((a, b) => rank(a) - rank(b));
  return sorted[Math.floor((sorted.length - 1) / 2)].level;
}

/** Compétence à travailler d'abord, ou null si toutes sont au même niveau. */
export function weakestSkill(results: PlacementResult[]) {
  const sorted = [...results].sort((a, b) => rank(a) - rank(b));
  return rank(sorted[0]) < rank(sorted[sorted.length - 1]) ? sorted[0] : null;
}

/** En dessous, les réponses hésitent entre deux niveaux. */
export const isUncertain = ({ confidence }: PlacementResult) => confidence < 0.6;
