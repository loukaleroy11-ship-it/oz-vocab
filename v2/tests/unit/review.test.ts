import { describe, expect, it } from "vitest";
import {
  buildSteps,
  checkTyped,
  choicesFor,
  describeInterval,
  describeReviewDate,
  describeTime,
  exerciseFor,
  safeDefinition,
  findGap,
  withoutListening,
  type ReviewItem,
} from "@/modules/review/domain";

const item = (changes: Partial<ReviewItem> = {}): ReviewItem => ({
  id: "0002aaaa-0000-4000-8000-000000000001",
  word_id: "w",
  lemma: "eat",
  kind: "word",
  word_class: "verb",
  phase: "initial",
  step: 0,
  repetitions: 0,
  translation: "manger",
  alternatives: [],
  definition: "to put food in your mouth and swallow it",
  explanation: null,
  examples: [{ en: "We eat at seven.", fr: "On mange à sept heures." }],
  pronunciations: [],
  others: ["go", "see", "run"].map((lemma) => ({ lemma, translation: `(${lemma})` })),
  intervals: { again: 1, hard: 1, good: 2, easy: 6 },
  ...changes,
});

describe("choix de l'exercice", () => {
  it("devient plus difficile d'étape en étape", () => {
    expect(exerciseFor(item())).toBe("choose_translation");
    expect(["listen", "choose_word"]).toContain(exerciseFor(item({ step: 1 })));
    expect(exerciseFor(item({ step: 2 }))).toBe("definition");
    expect(exerciseFor(item({ step: 3 }))).toBe("gap");
  });

  it("remplace l'écoute par la même question à l'écrit, et rien d'autre", () => {
    expect(withoutListening("listen")).toBe("choose_translation");
    expect(withoutListening("gap")).toBe("gap");
  });

  it("varie ensuite, et ne demande jamais ce que la fiche ne contient pas", () => {
    const rounds = (changes: Partial<ReviewItem>) =>
      new Set(Array.from({ length: 12 }, (_, repetitions) => exerciseFor(item({ phase: "adaptive", repetitions, ...changes }))));
    expect(rounds({})).toEqual(new Set(["listen", "type_word", "gap", "own_sentence", "explain"]));
    expect(rounds({ definition: null, examples: [] })).toEqual(new Set(["listen", "type_word", "own_sentence"]));
    expect(exerciseFor(item({ step: 2, definition: null }))).toBe("type_word");
    expect(exerciseFor(item({ step: 2, definition: "to eat food" }))).toBe("type_word");
    expect(exerciseFor(item({ step: 3, examples: [] }))).toBe("type_word");
  });
});

it("ne cache que le mot entier dans un exemple", () => {
  const gap = (lemma: string, en: string) => findGap({ lemma, examples: [{ en, fr: "x" }] });
  expect(gap("eat", "We eat at seven.")).toMatchObject({ before: "We ", after: " at seven." });
  expect(gap("a", "A cat has a tail.")).toMatchObject({ before: "", after: " cat has a tail." });
  expect(gap("give up", "Don't give up!")).toMatchObject({ after: "!" });
  expect(gap("eat", "The heat is great.")).toBeNull();
  expect(gap("don", "They don't know.")).toBeNull();
});

it("présente un mot nouveau deux questions avant de l'interroger", () => {
  const items = ["a", "b", "c", "d", "e"].map((id) => item({ id: `0001${id}`, lemma: id }));
  const view = (steps: ReturnType<typeof buildSteps>) =>
    steps.map((step) => `${step.kind === "discover" ? "+" : "?"}${step.item.lemma}`).join(" ");
  const steps = buildSteps(items);
  expect(view(steps)).toBe("+a +b +c ?a +d ?b +e ?c ?d ?e");
  expect(view(buildSteps(items.map((entry) => ({ ...entry, step: 2 }))))).toBe("?a ?b ?c ?d ?e");
  expect(view(buildSteps(items.slice(0, 1)))).toBe("+a ?a");
});

it("propose quatre réponses différentes, dont la bonne", () => {
  expect(new Set(choicesFor(item(), "translation"))).toEqual(new Set(["manger", "(go)", "(see)", "(run)"]));
  expect(choicesFor(item(), "lemma")).toHaveLength(4);
});

it("accepte une faute de frappe dans un mot assez long, pas dans un mot court", () => {
  const check = (lemma: string, typed: string, spelling: string | null = null) =>
    checkTyped({ lemma, pronunciations: [{ accent: "en-US", ipa: "", spelling }] }, typed);
  expect(check("colour", " Colour. ")).toBe("right");
  expect(check("colour", "color", "color")).toBe("right");
  for (const typed of ["becuase", "becaus", "becauuse", "bacause"]) expect(check("because", typed)).toBe("almost");
  for (const typed of ["becos", "", "before"]) expect(check("because", typed)).toBe("wrong");
  expect(check("eat", "eats")).toBe("wrong");
  expect(check("don't", "don’t")).toBe("right");
});

it("annonce les dates simplement, dans le fuseau de l'utilisateur", () => {
  expect([0, 1, 4, 45, 90, 365].map(describeInterval)).toEqual([
    "aujourd'hui", "demain", "dans 4 jours", "dans 45 jours", "dans 3 mois", "dans 1 an",
  ]);
  const now = new Date("2027-01-04T15:00:00Z");
  // 23 h à Perth : minuit approche, la révision de demain commence dans une heure.
  expect(describeReviewDate(new Date("2027-01-04T16:00:00Z"), "Australia/Perth", now)).toBe("demain");
  expect(describeReviewDate(new Date("2027-01-04T16:00:00Z"), "Europe/Paris", now)).toBe("aujourd'hui");
  expect(describeReviewDate(new Date("2027-01-07T00:00:00Z"), "UTC", now)).toBe("le jeudi 7 janvier");
  expect([45, 60, 125].map(describeTime)).toEqual(["45 s", "1 min", "2 min 05"]);
});

describe("safeDefinition", () => {
  it("cache une définition qui contient le mot, et montre les autres", () => {
    expect(safeDefinition(item({ definition: "to eat food" }))).toBeNull();
    expect(safeDefinition(item({ definition: null }))).toBeNull();
    expect(safeDefinition(item())).toBe("to put food in your mouth and swallow it");
  });
});
