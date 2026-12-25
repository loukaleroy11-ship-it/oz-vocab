import { describe, expect, it } from "vitest";
import {
  catalogHref,
  frequencyBand,
  normalizeSearch,
  parseFilters,
  pickVoice,
  searchPattern,
} from "@/modules/vocabulary/domain";
import { personalWordSchema } from "@/modules/vocabulary/schema";

describe("filtres du catalogue", () => {
  it("ignore les valeurs inconnues", () => {
    expect(parseFilters({ niveau: "Z9", categorie: "x", frequence: ["common"], liste: "tout", page: "-2" })).toEqual({
      search: "",
      list: "tous",
      level: null,
      category: null,
      frequency: null,
      page: 1,
    });
  });

  it("survit à un aller-retour par l'adresse", () => {
    const filters = parseFilters({ q: "é&à", niveau: "B1", categorie: "phrasal-verbs", liste: "suivis", page: "3" });
    const url = new URL(catalogHref(filters), "http://x");
    expect(parseFilters(Object.fromEntries(url.searchParams))).toEqual(filters);
    expect(catalogHref(parseFilters({}))).toBe("/vocabulary");
  });

  it("neutralise les caractères spéciaux d'une recherche", () => {
    expect(normalizeSearch("Œuvre d’École")).toBe("oeuvre d'ecole");
    expect(searchPattern("50%_\\")).toBe("%50\\%\\_\\\\%");
  });
});

it("classe les fréquences aux bons seuils", () => {
  expect([1000, 999, 100, 99].map((value) => frequencyBand(value)?.value)).toEqual([
    "very_common",
    "common",
    "common",
    "less_common",
  ]);
  expect(frequencyBand(null)).toBeUndefined();
});

describe("choix de la voix", () => {
  const voices = [{ lang: "fr-FR" }, { lang: "en_US" }, { lang: "en-GB" }, { lang: "en-GB", localService: true }];
  it("prend l'accent demandé, de préférence une voix de l'appareil", () => {
    expect(pickVoice(voices, "en-GB")).toEqual({ voice: voices[3], accent: "en-GB" });
    expect(pickVoice(voices, "en-US")?.voice).toBe(voices[1]);
  });
  it("signale l'accent réel quand le bon manque", () => {
    expect(pickVoice(voices, "en-AU")?.accent).toBe("en-GB");
    expect(pickVoice([{ lang: "fr-FR" }], "en-AU")).toBeNull();
  });
});

describe("mot personnel", () => {
  const word = {
    lemma: " billabong ",
    wordClass: "noun",
    translation: "mare ; étang;",
    definition: "",
    note: "",
    exampleEn: "",
    exampleFr: "",
  };
  it("sépare les traductions et vide les champs facultatifs", () => {
    expect(personalWordSchema.parse(word)).toMatchObject({
      lemma: "billabong",
      translation: "mare",
      alternatives: ["étang"],
      definition: null,
    });
  });
  it("refuse un mot sans traduction ou un exemple sans traduction", () => {
    expect(personalWordSchema.safeParse({ ...word, translation: " ; " }).success).toBe(false);
    const result = personalWordSchema.safeParse({ ...word, exampleEn: "A billabong." });
    expect(result.error?.issues[0].path).toEqual(["exampleFr"]);
  });
});
