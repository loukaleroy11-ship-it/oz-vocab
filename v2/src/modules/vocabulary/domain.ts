import { CEFR_LEVELS, type CefrLevel } from "@/modules/dashboard/domain";

export const WORD_CLASSES = [
  { value: "verb", label: "Verbe", plural: "Verbes" },
  { value: "noun", label: "Nom", plural: "Noms" },
  { value: "adjective", label: "Adjectif", plural: "Adjectifs" },
  { value: "adverb", label: "Adverbe", plural: "Adverbes" },
  { value: "preposition", label: "Préposition", plural: "Prépositions" },
  { value: "pronoun", label: "Pronom", plural: "Pronoms" },
  { value: "determiner", label: "Déterminant", plural: "Déterminants" },
  { value: "conjunction", label: "Conjonction", plural: "Conjonctions" },
  { value: "interjection", label: "Interjection", plural: "Interjections" },
  { value: "number", label: "Nombre", plural: "Nombres" },
  { value: "other", label: "Autre", plural: "Autres" },
] as const;
export type WordClass = (typeof WORD_CLASSES)[number]["value"];

export const WORD_KINDS = ["word", "expression", "phrasal_verb"] as const;
export type WordKind = (typeof WORD_KINDS)[number];

export const FREQUENCY_BANDS = [
  { value: "very_common", label: "Très courant" },
  { value: "common", label: "Courant" },
  { value: "less_common", label: "Moins courant" },
] as const;
export type FrequencyBand = (typeof FREQUENCY_BANDS)[number]["value"];

/** Mêmes seuils que la vue vocabulary_catalog, en occurrences par million de mots. */
export function frequencyBand(perMillion: number | null) {
  if (perMillion === null) return undefined;
  return FREQUENCY_BANDS[perMillion >= 1000 ? 0 : perMillion >= 100 ? 1 : 2];
}

export const REGISTERS = {
  neutral: "Courant",
  informal: "Familier",
  formal: "Formel",
  professional: "Professionnel",
} as const;

export const ACCENT_LABELS = {
  "en-GB": "britannique",
  "en-US": "américain",
  "en-AU": "australien",
} as const;
export type Accent = keyof typeof ACCENT_LABELS;

/** Listes du catalogue : tout, mots en cours, mots acquis, mots ajoutés par l'utilisateur. */
export const WORD_LISTS = [
  { value: "tous", label: "Tous" },
  { value: "suivis", label: "En cours" },
  { value: "acquis", label: "Acquis" },
  { value: "perso", label: "Ajoutés" },
] as const;
export type WordList = (typeof WORD_LISTS)[number]["value"];

type CategoryFilter = { column: "word_class" | "kind" | "categories"; value: string };

/** Catégories proposées dans le filtre. Certaines sont des natures, d'autres des regroupements. */
export const CATEGORIES: ReadonlyArray<{ value: string; label: string; filter: CategoryFilter }> = [
  ...WORD_CLASSES.filter(({ value }) => !["other", "interjection", "number"].includes(value)).map(
    ({ value, plural }) => ({ value, label: plural, filter: { column: "word_class" as const, value } }),
  ),
  {
    value: "connecteurs-logiques",
    label: "Connecteurs logiques",
    filter: { column: "categories", value: "connecteurs-logiques" },
  },
  { value: "expressions", label: "Expressions courantes", filter: { column: "kind", value: "expression" } },
  { value: "phrasal-verbs", label: "Phrasal verbs", filter: { column: "kind", value: "phrasal_verb" } },
  {
    value: "verbes-irreguliers",
    label: "Verbes irréguliers",
    filter: { column: "categories", value: "verbes-irreguliers" },
  },
];

export type CatalogFilters = {
  search: string;
  list: WordList;
  level: CefrLevel | null;
  category: string | null;
  frequency: FrequencyBand | null;
  page: number;
};

type SearchParams = Record<string, string | string[] | undefined>;

function pick<T extends string>(value: string | string[] | undefined, allowed: readonly T[]): T | null {
  return allowed.find((item) => item === value) ?? null;
}

/** Lit les filtres dans l'adresse de la page. Une valeur inconnue est ignorée. */
export function parseFilters(params: SearchParams): CatalogFilters {
  const page = Number(params.page);
  return {
    search: typeof params.q === "string" ? params.q.trim().slice(0, 80) : "",
    list: pick(params.liste, WORD_LISTS.map(({ value }) => value)) ?? "tous",
    level: pick(params.niveau, CEFR_LEVELS),
    category: pick(params.categorie, CATEGORIES.map(({ value }) => value)),
    frequency: pick(params.frequence, FREQUENCY_BANDS.map(({ value }) => value)),
    page: Number.isInteger(page) && page > 0 && page < 10_000 ? page : 1,
  };
}

/** Adresse du catalogue avec ces filtres, sans les valeurs par défaut. */
export function catalogHref(filters: Partial<CatalogFilters>) {
  const query = new URLSearchParams();
  if (filters.list && filters.list !== "tous") query.set("liste", filters.list);
  if (filters.search) query.set("q", filters.search);
  if (filters.level) query.set("niveau", filters.level);
  if (filters.category) query.set("categorie", filters.category);
  if (filters.frequency) query.set("frequence", filters.frequency);
  if (filters.page && filters.page > 1) query.set("page", String(filters.page));
  const text = query.toString();
  return text ? `/vocabulary?${text}` : "/vocabulary";
}

/** Même règle que private.normalize_search dans la base. */
export function normalizeSearch(text: string) {
  return text
    .toLowerCase()
    .replaceAll("œ", "oe")
    .replaceAll("’", "'")
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "");
}

/** Motif LIKE qui contient le texte, dont les caractères spéciaux sont neutralisés. */
export function searchPattern(text: string) {
  return `%${normalizeSearch(text).replace(/[\\%_]/g, "\\$&")}%`;
}

/** Nature affichée : « Phrasal verb » est plus utile que « Verbe ». */
export function describeWord(kind: WordKind, wordClass: WordClass) {
  if (kind === "phrasal_verb") return "Phrasal verb";
  if (kind === "expression") return "Expression";
  return WORD_CLASSES.find(({ value }) => value === wordClass)!.label;
}

type VoiceLike = { lang: string; localService?: boolean };

/**
 * Choisit la voix de l'appareil pour un accent. Sans voix exacte, une autre voix anglaise
 * est rendue avec son accent réel, pour que l'interface le dise.
 */
export function pickVoice<V extends VoiceLike>(voices: readonly V[], accent: Accent) {
  // Android écrit « en_GB » là où les autres écrivent « en-GB ».
  const language = (voice: V) => voice.lang.replace("_", "-").toLowerCase();
  const find = (wanted: string) => {
    const matching = voices.filter((voice) => language(voice) === wanted.toLowerCase());
    return matching.find((voice) => voice.localService) ?? matching[0];
  };
  for (const candidate of [accent, "en-GB", "en-US", "en-AU"] as const) {
    const voice = find(candidate);
    if (voice) return { voice, accent: candidate };
  }
  return null;
}
