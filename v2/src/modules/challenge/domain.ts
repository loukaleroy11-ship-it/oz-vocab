import { pickOthers, selectPool, type GameWord } from "@/modules/games/domain";
import { seededRandom, shuffle } from "@/modules/play/random";

/** Durée du défi, en secondes. */
export const CHALLENGE_SECONDS = 120;
/** Assez de questions pour qu'une personne rapide n'arrive jamais au bout. */
const QUESTION_COUNT = 120;
/** Mots tirés du catalogue, dans l'ordre d'apprentissage, quand la liste est encore courte. */
const MINIMUM_WORDS = 40;

export type Question = {
  word_id: string;
  lemma: string;
  translation: string;
  /** Langue du mot affiché. Les propositions sont dans l'autre langue. */
  from: "en" | "fr";
  choices: string[];
};

/**
 * Le défi du jour. « words » suit l'ordre d'apprentissage. Les mots de l'utilisateur passent
 * d'abord, puis les premiers du catalogue. Chaque tour change l'ordre et le sens de la traduction.
 */
export function buildChallenge(words: GameWord[], day: string): Question[] {
  const followed = words.filter((word) => word.isFollowed).length;
  const pool = selectPool(words, Math.max(MINIMUM_WORDS, followed), day);
  const random = seededRandom(day);
  const questions: Question[] = [];
  for (let round = 0; questions.length < QUESTION_COUNT; round++) {
    const before = questions.length;
    for (const [place, word] of shuffle(pool, random).entries()) {
      const wrong = pickOthers(word, words, 3, random);
      if (wrong.length < 3) continue;
      const from = (place + round) % 2 === 0 ? "en" : "fr";
      const answer = (item: GameWord) => (from === "en" ? item.translation : item.lemma);
      questions.push({
        word_id: word.word_id,
        lemma: word.lemma,
        translation: word.translation,
        from,
        choices: shuffle([word, ...wrong], random).map(answer),
      });
    }
    if (questions.length === before) break;
  }
  return questions.slice(0, QUESTION_COUNT);
}

export const rightChoice = (question: Question) => (question.from === "en" ? question.translation : question.lemma);

/** Meilleur score du jour et record, gardés sur l'appareil. */
export type ChallengeScores = { day: string; best: number; record: number };

export function parseScores(text: string | null): ChallengeScores | null {
  try {
    const value: unknown = JSON.parse(text ?? "null");
    if (typeof value !== "object" || value === null) return null;
    const { day, best, record } = value as Record<string, unknown>;
    return typeof day === "string" && Number.isInteger(best) && Number.isInteger(record)
      ? { day, best: best as number, record: record as number }
      : null;
  } catch {
    return null;
  }
}

export function addScore(previous: ChallengeScores | null, day: string, score: number): ChallengeScores {
  return {
    day,
    best: Math.max(score, previous?.day === day ? previous.best : 0),
    record: Math.max(score, previous?.record ?? 0),
  };
}
