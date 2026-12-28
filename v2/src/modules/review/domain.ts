import type { Accent, WordClass, WordKind } from "@/modules/vocabulary/domain";
import { normalizeSearch } from "@/modules/vocabulary/domain";

/** Les quatre réponses possibles, de l'oubli à la maîtrise. */
export const RATINGS = [
  { value: "again", label: "Je ne connais pas" },
  { value: "hard", label: "J'ai eu des difficultés" },
  { value: "good", label: "Je connais" },
  { value: "easy", label: "Je connais parfaitement" },
] as const;
export type Rating = (typeof RATINGS)[number]["value"];

export const EXERCISES = [
  "choose_translation",
  "choose_word",
  "listen",
  "definition",
  "type_word",
  "gap",
  "own_sentence",
  "explain",
] as const;
export type Exercise = (typeof EXERCISES)[number];

export type ReviewItem = {
  /** Identifiant du mot dans la liste de l'utilisateur. */
  id: string;
  word_id: string;
  lemma: string;
  kind: WordKind;
  word_class: WordClass;
  phase: "initial" | "adaptive" | "relearning";
  step: number;
  repetitions: number;
  translation: string;
  alternatives: string[];
  definition: string | null;
  explanation: string | null;
  examples: Array<{ en: string; fr: string }>;
  pronunciations: Array<{ accent: Accent; ipa: string; spelling: string | null }>;
  others: Array<{ lemma: string; translation: string }>;
  intervals: Record<Rating, number>;
};

/** Ce qu'il faut pour afficher l'essentiel d'une fiche. */
export type CardWord = Pick<
  ReviewItem,
  | "word_id" | "lemma" | "kind" | "word_class" | "translation" | "alternatives"
  | "definition" | "explanation" | "examples" | "pronunciations"
>;

/** Un exemple où le mot apparaît tel quel, coupé autour de lui. */
export function findGap(item: Pick<ReviewItem, "lemma" | "examples">) {
  const word = item.lemma.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const pattern = new RegExp(`(?<![\\p{L}'’-])${word}(?![\\p{L}'’-])`, "iu");
  for (const example of item.examples) {
    const found = pattern.exec(example.en);
    if (!found) continue;
    return {
      word: found[0],
      before: example.en.slice(0, found.index),
      after: example.en.slice(found.index + found[0].length),
      translation: example.fr,
    };
  }
  return null;
}

/** La définition, sauf si elle contient le mot : elle donnerait la réponse. */
export function safeDefinition(item: Pick<ReviewItem, "lemma" | "definition">) {
  if (item.definition === null) return null;
  return normalizeSearch(item.definition).includes(normalizeSearch(item.lemma)) ? null : item.definition;
}

/** L'exercice devient plus difficile à mesure que le mot est mieux connu. */
export function exerciseFor(item: ReviewItem): Exercise {
  const hasDefinition = safeDefinition(item) !== null;
  const hasGap = findGap(item) !== null;
  if (item.phase === "relearning") return "choose_word";
  if (item.phase === "initial") {
    if (item.step === 0) return "choose_translation";
    if (item.step === 1) return parseInt(item.id.slice(-1), 16) % 2 === 0 ? "listen" : "choose_word";
    if (item.step === 2) return hasDefinition ? "definition" : "type_word";
    return hasGap ? "gap" : "type_word";
  }
  const rotation = EXERCISES.filter(
    (exercise) =>
      exercise === "listen" ||
      exercise === "type_word" ||
      exercise === "own_sentence" ||
      (exercise === "gap" && hasGap) ||
      (exercise === "explain" && item.definition !== null),
  );
  return rotation[item.repetitions % rotation.length];
}

/** Sans son, la même question se pose à l'écrit : elle ne compte ni comme fausse ni comme écoutée. */
export const withoutListening = (exercise: Exercise): Exercise =>
  exercise === "listen" ? "choose_translation" : exercise;

export type Step =
  | { kind: "discover"; item: ReviewItem }
  /** Une reprise fait travailler un mot oublié sans changer sa prochaine date. */
  | { kind: "exercise"; item: ReviewItem; exercise: Exercise; isRetry: boolean };

/** Un mot nouveau est présenté deux questions avant la sienne, pour qu'elle fasse appel à la mémoire. */
const DISCOVERY_LEAD = 2;

export function buildSteps(items: ReviewItem[]): Step[] {
  return items.flatMap((item, index): Step[] => {
    const discovered = items.filter(
      (candidate, place) =>
        candidate.phase === "initial" && candidate.step === 0 && Math.max(0, place - DISCOVERY_LEAD) === index,
    );
    return [
      ...discovered.map((candidate) => ({ kind: "discover" as const, item: candidate })),
      { kind: "exercise", item, exercise: exerciseFor(item), isRetry: false },
    ];
  });
}

/** Reprise en fin de session, avec un exercice différent de celui qui a échoué. */
export const retryStep = (item: ReviewItem, failed: Exercise): Step => ({
  kind: "exercise",
  item,
  exercise: failed === "choose_translation" ? "choose_word" : "choose_translation",
  isRetry: true,
});

/** Propositions mélangées, toujours dans le même ordre pour un même mot. */
export function choicesFor(item: ReviewItem, field: "lemma" | "translation") {
  const choices = item.others.map((other) => other[field]);
  const place = parseInt(item.id.slice(0, 4), 16) % (choices.length + 1);
  return [...choices.slice(0, place), item[field], ...choices.slice(place)];
}

const simplify = (text: string) =>
  normalizeSearch(text)
    .replace(/[.!?,;:]/g, "")
    .replace(/\s+/g, " ")
    .trim();

/** Vrai si une seule lettre est ajoutée, oubliée, remplacée ou échangée avec sa voisine. */
function isOneSlipAway(a: string, b: string) {
  if (Math.abs(a.length - b.length) > 1) return false;
  let start = 0;
  while (start < a.length && a[start] === b[start]) start++;
  const [restA, restB] = [a.slice(start), b.slice(start)];
  return (
    restA.slice(1) === restB.slice(1) ||
    restA.slice(1) === restB ||
    restA === restB.slice(1) ||
    (restA[0] === restB[1] && restA[1] === restB[0] && restA.slice(2) === restB.slice(2))
  );
}

/** Réponse écrite : juste, presque juste (une faute de frappe dans un mot assez long), ou fausse. */
export function checkTyped(item: Pick<ReviewItem, "lemma" | "pronunciations">, typed: string) {
  const given = simplify(typed);
  const accepted = [item.lemma, ...item.pronunciations.flatMap(({ spelling }) => spelling ?? [])].map(simplify);
  if (accepted.includes(given)) return "right";
  return accepted.some((word) => word.length >= 5 && isOneSlipAway(given, word)) ? "almost" : "wrong";
}

/**
 * La première leçon du jour sert à apprendre et à revoir les mots prévus. Les leçons d'exercices
 * s'ouvrent ensuite, ou tout de suite s'il n'y a rien de prévu.
 */
export const needsFirstLesson = (overview: { open_remaining: number; due: number; new: number }, isDone: boolean) =>
  overview.open_remaining > 0 || (!isDone && overview.due + overview.new > 0);

/** « demain », « dans 4 jours », « dans 2 mois ». */
export function describeInterval(days: number) {
  if (days <= 0) return "aujourd'hui";
  if (days === 1) return "demain";
  if (days < 60) return `dans ${days} jours`;
  const months = Math.round(days / 30.4);
  return months < 12 ? `dans ${months} mois` : "dans 1 an";
}

export function describeTime(seconds: number) {
  if (seconds < 60) return `${seconds} s`;
  const rest = seconds % 60;
  return rest ? `${Math.floor(seconds / 60)} min ${String(rest).padStart(2, "0")}` : `${seconds / 60} min`;
}

/** Date d'une révision dans le fuseau de l'utilisateur : « aujourd'hui », « demain » ou « jeudi 7 janvier ». */
export function describeReviewDate(date: Date, timeZone: string, now = new Date()) {
  const day = (value: Date) => Date.parse(new Intl.DateTimeFormat("en-CA", { timeZone }).format(value));
  const days = (day(date) - day(now)) / 86_400_000;
  if (days < 2) return describeInterval(days);
  return `le ${new Intl.DateTimeFormat("fr-FR", { weekday: "long", day: "numeric", month: "long", timeZone }).format(date)}`;
}
