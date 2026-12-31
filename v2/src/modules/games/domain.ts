import { findGap, type CardWord } from "@/modules/review/domain";
import { seededRandom, shuffle } from "@/modules/play/random";
import recordedKeys from "@/modules/vocabulary/recorded.json";
import { recordingKey } from "@/modules/vocabulary/recording-key.mjs";

export type GameWord = CardWord & {
  isFollowed: boolean;
  /** Mot déclaré acquis ou retiré de la liste : il peut servir de mauvaise réponse, jamais de question. */
  isSetAside: boolean;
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
  return [...followed, ...words.filter((word) => !word.isFollowed && !word.isSetAside && isVivid(word))].slice(0, size);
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

export type Sentence = GameWord["examples"][number];

/** Phrases qui ont un enregistrement : les seules à servir pour l'oral. */
const recorded = new Set(recordedKeys);
const hasRecording = (text: string) => recorded.has(recordingKey(text));

const firstWord = (text: string) => text.split(" ")[0].toLowerCase();

/** Traductions proposées : les fausses commencent comme la vraie ou ont la même longueur, pour obliger à tout écouter. */
export function meaningChoices(sentence: Sentence, sentences: readonly Sentence[], random: () => number) {
  const distance = ({ en }: Sentence) =>
    Math.abs(en.length - sentence.en.length) - (firstWord(en) === firstWord(sentence.en) ? 10 : 0);
  const others = sentences.filter(({ en, fr }) => en !== sentence.en && fr !== sentence.fr);
  const close = shuffle(others, random)
    .sort((a, b) => distance(a) - distance(b))
    .slice(0, 8);
  const wrong = [...new Set(shuffle(close, random).map(({ fr }) => fr))].slice(0, 3);
  return shuffle([sentence.fr, ...wrong], random);
}

type SilentStep =
  | ({ kind: "guess" } & GuessRound)
  | ({ kind: "gap" } & GapRound)
  | { kind: "pairs"; board: PairBoard }
  | { kind: "write"; word: GameWord; sentence: Sentence };

/** « instead » : l'exercice posé à qui ne peut pas écouter ou parler. */
type OralStep =
  | { kind: "listen"; word: GameWord; sentence: Sentence; choices: string[]; instead: SilentStep }
  | { kind: "speak"; word: GameWord; sentence: Sentence; instead: SilentStep };

export type LessonStep = SilentStep | OralStep;

/** L'exercice à poser selon ce que la personne peut faire. Parler demande aussi d'écouter, pour comparer. */
export function playableStep(step: LessonStep, { canListen, canSpeak }: { canListen: boolean; canSpeak: boolean }) {
  if (step.kind === "listen" && !canListen) return step.instead;
  if (step.kind === "speak" && !(canListen && canSpeak)) return step.instead;
  return step;
}

/** Mots d'une leçon : au moins la moitié parmi les derniers appris, le reste au hasard parmi les plus anciens. */
const LESSON_WORDS = 12;
const RECENT_WORDS = 10;
/** Un exercice par mot, dans cet ordre de priorité quand il y a peu de mots. */
const LESSON_PLAN = ["guess", "gap", "listen", "speak", "write", "listen", "speak", "gap", "guess"] as const;

/** Une leçon d'exercices sur les mots déjà appris, dans un ordre au hasard. */
export function buildLesson(words: readonly GameWord[], seed: string, canPlay = hasRecording): LessonStep[] {
  const random = seededRandom(seed);
  const learned = words
    .filter(({ reviewedAt }) => reviewedAt !== null)
    .toSorted((a, b) => Date.parse(b.reviewedAt!) - Date.parse(a.reviewedAt!));
  const recent = shuffle(learned.slice(0, RECENT_WORDS), random);
  const older = shuffle(learned.slice(RECENT_WORDS), random).slice(0, LESSON_WORDS / 2);
  const pool = shuffle([...recent.slice(0, LESSON_WORDS - older.length), ...older], random);
  const sentences = words.flatMap(({ examples }) => examples);

  const guess = (word: GameWord): SilentStep => ({ kind: "guess", ...guessRound(word, words, random) });
  const gap = (word: GameWord): SilentStep => {
    const [round] = buildGaps([word], words, seed, 1);
    return round ? { kind: "gap", ...round } : guess(word);
  };
  const build = (kind: (typeof LESSON_PLAN)[number], word: GameWord): LessonStep => {
    if (kind === "guess") return guess(word);
    if (kind === "gap") return gap(word);
    const sentence = word.examples.find(({ en }) => kind === "write" || canPlay(en));
    if (!sentence) return gap(word);
    if (kind === "write") return { kind, word, sentence };
    return kind === "listen"
      ? { kind, word, sentence, choices: meaningChoices(sentence, sentences, random), instead: guess(word) }
      : { kind, word, sentence, instead: gap(word) };
  };

  // Un seul mot suffit pour deux exercices ; au-delà, chaque mot ne sert qu'une fois hors des paires.
  const plan = pool.length === 0 ? [] : LESSON_PLAN.slice(0, Math.max(2, pool.length));
  return shuffle<LessonStep>(
    [
      ...plan.map((kind, place) => build(kind, pool[place % pool.length])),
      ...buildPairs(pool, seed, 1).map((board) => ({ kind: "pairs" as const, board })),
    ],
    random,
  );
}
