import type { GoalTargets } from "./options";

const REVIEW_SESSION_MINUTES = 5;
const TEN_WORDS_MINUTES = 5;
/** Au-delà de deux sessions de retard, on rattrape avant d'ajouter des mots. */
const REVIEW_BACKLOG_LIMIT = 40;

/**
 * Propose des objectifs qui tiennent dans le temps disponible.
 * Ordre : réviser, apprendre des mots, pratiquer, puis varier.
 */
export function suggestGoals(minutes: number, wordsDue: number): GoalTargets {
  const goals: GoalTargets = { review_sessions: 1 };
  let remaining = minutes - REVIEW_SESSION_MINUTES;

  if (wordsDue <= REVIEW_BACKLOG_LIMIT && remaining >= TEN_WORDS_MINUTES) {
    goals.new_words = 10;
    remaining -= TEN_WORDS_MINUTES;
  }
  if (remaining >= 10) {
    goals.conversation_minutes = 10;
    remaining -= 10;
  }
  if (remaining >= 10) {
    goals.grammar_minutes = 10;
    remaining -= 10;
  }
  if (remaining >= 15) {
    goals.reading_minutes = 15;
    remaining -= 15;
  }
  if (goals.new_words && remaining >= TEN_WORDS_MINUTES) {
    goals.new_words = 20;
  }
  return goals;
}
