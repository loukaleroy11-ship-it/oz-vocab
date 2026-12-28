import { findGap, type CardWord } from "@/modules/review/domain";
import { seededRandom, shuffle } from "@/modules/play/random";

export type GameWord = CardWord & {
  isFollowed: boolean;
  /** Dernière révision, ou null si le mot n'a pas encore été appris. */
  reviewedAt: string | null;
};

type Meaning = Pick<GameWord, "lemma" | "translation" | "alternatives">;
const meanings = (word: Meaning) => [word.translation, ...word.alternatives].map((text) => text.toLowerCase());

/** Deux mots qui partagent une traduction ne peuvent pas être proposés ensemble. */
const isAmbiguous = (a: Meaning, b: Meaning) =>
  a.lemma.toLowerCase() === b.lemma.toLowerCase() || meanings(a).some((meaning) => meanings(b).includes(meaning));

/** Mauvaises réponses : d'abord des mots de même nature, qui obligent à connaître le sens. */
export function pickOthers(word: GameWord, words: readonly GameWord[], count: number, random: () => number) {
  const others: GameWord[] = [];
  const candidates = shuffle(words, random).sort(
    (a, b) => Number(b.word_class === word.word_class) - Number(a.word_class === word.word_class),
  );
  for (const candidate of candidates) {
    if (others.length === count) break;
    if (![word, ...others].some((chosen) => isAmbiguous(chosen, candidate))) others.push(candidate);
  }
  return others;
}

/** Noms, verbes, adjectifs et adverbes : plus parlants dans un jeu que « of » ou « at ». */
const isVivid = ({ word_class }: Pick<GameWord, "word_class">) =>
  ["noun", "verb", "adjective", "adverb"].includes(word_class);

/** Les mots de l'utilisateur d'abord, puis les premiers du catalogue. « words » suit l'ordre d'apprentissage. */
export function selectPool(words: readonly GameWord[], size: number, seed: string) {
  const followed = shuffle(words.filter((word) => word.isFollowed), seededRandom(seed));
  return [...followed, ...words.filter((word) => !word.isFollowed && isVivid(word))].slice(0, size);
}

export type GuessRound = { word: GameWord; choices: string[] };

const guessRound = (word: GameWord, words: readonly GameWord[], random: () => number): GuessRound => ({
  word,
  choices: shuffle([word, ...pickOthers(word, words, 3, random)], random).map(({ translation }) => translation),
});

export type PairBoard = { words: GameWord[]; right: GameWord[] };

export function buildPairs(pool: readonly GameWord[], seed: string, boards: number, size = 5): PairBoard[] {
  const random = seededRandom(seed);
  const left = shuffle(pool, random);
  return Array.from({ length: boards }, () => {
    const words: GameWord[] = [];
    for (let place = 0; place < left.length && words.length < size; ) {
      if (words.some((chosen) => isAmbiguous(chosen, left[place]))) place++;
      else words.push(...left.splice(place, 1));
    }
    return { words, right: shuffle(words, random) };
  }).filter(({ words }) => words.length === size);
}

export type GapRound = { word: GameWord; gap: NonNullable<ReturnType<typeof findGap>>; choices: string[] };

/** Les phrases viennent de « pool », les mauvaises réponses de « words ». */
export function buildGaps(pool: readonly GameWord[], words: readonly GameWord[], seed: string, count: number): GapRound[] {
  const random = seededRandom(seed);
  return shuffle(pool, random)
    .flatMap((word) => {
      const gap = findGap(word);
      return gap ? [{ word, gap }] : [];
    })
    .slice(0, count)
    .map(({ word, gap }) => ({
      word,
      gap,
      choices: shuffle([word, ...pickOthers(word, words, 3, random)], random).map(({ lemma }) => lemma),
    }));
}

export type LessonStep =
  | ({ kind: "guess" } & GuessRound)
  | ({ kind: "gap" } & GapRound)
  | { kind: "pairs"; board: PairBoard };

/** Mots d'une leçon : au moins la moitié parmi les derniers appris, le reste au hasard parmi les plus anciens. */
const LESSON_WORDS = 12;
const RECENT_WORDS = 10;

/** Une leçon d'exercices sur les mots déjà appris : deviner, paires et mot à trou dans un ordre au hasard. */
export function buildLesson(words: readonly GameWord[], seed: string): LessonStep[] {
  const random = seededRandom(seed);
  const learned = words
    .filter(({ reviewedAt }) => reviewedAt !== null)
    .toSorted((a, b) => Date.parse(b.reviewedAt!) - Date.parse(a.reviewedAt!));
  const recent = shuffle(learned.slice(0, RECENT_WORDS), random);
  const older = shuffle(learned.slice(RECENT_WORDS), random).slice(0, LESSON_WORDS / 2);
  const pool = [...recent.slice(0, LESSON_WORDS - older.length), ...older];

  const gaps = buildGaps(pool, words, seed, 4);
  const asked = new Set(gaps.map(({ word }) => word));
  // Un mot déjà demandé dans une phrase passe en dernier : la leçon en fait travailler davantage.
  const others = shuffle(pool, random).sort((a, b) => Number(asked.has(a)) - Number(asked.has(b)));
  return shuffle<LessonStep>(
    [
      ...gaps.map((round) => ({ kind: "gap" as const, ...round })),
      ...others.slice(0, 4).map((word) => ({ kind: "guess" as const, ...guessRound(word, words, random) })),
      ...buildPairs(pool, seed, 2).map((board) => ({ kind: "pairs" as const, board })),
    ],
    random,
  );
}
