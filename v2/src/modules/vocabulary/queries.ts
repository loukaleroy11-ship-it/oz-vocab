import "server-only";
import { notFound } from "next/navigation";
import { cache } from "react";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { CEFR_LEVELS } from "@/modules/dashboard/domain";
import {
  CATEGORIES,
  normalizeSearch,
  REGISTERS,
  searchPattern,
  WORD_CLASSES,
  WORD_KINDS,
  type Accent,
  type CatalogFilters,
  type WordClass,
} from "./domain";

export const PAGE_SIZE = 30;

const wordClass = z.enum(WORD_CLASSES.map(({ value }) => value) as [WordClass, ...WordClass[]]);
const accent = z.enum(["en-GB", "en-US", "en-AU"] satisfies Accent[]);
const learningStatus = z.enum(["learning", "acquired", "suspended"]).nullable();

const catalogRows = z.array(
  z.object({
    id: z.string(),
    lemma: z.string(),
    word_class: wordClass,
    kind: z.enum(WORD_KINDS),
    cefr_level: z.enum(CEFR_LEVELS).nullable(),
    is_personal: z.boolean(),
    translation_fr: z.string().nullable(),
    learning_status: learningStatus,
  }),
);
export type CatalogWord = z.infer<typeof catalogRows>[number];

const setAsideRows = z.array(
  z.object({ word_id: z.string(), review_history: z.array(z.object({ rating: z.string() })) }),
);

/**
 * Mots déclarés acquis : mis de côté juste après « je connais parfaitement ». Ils ne reviennent plus
 * en révision, mais comptent comme acquis partout où l'utilisateur voit ses mots.
 */
export const getKnownWords = cache(async (): Promise<Set<string>> => {
  const user = await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("user_vocabulary")
    .select("word_id, review_history (rating)")
    .eq("user_id", user.id)
    .eq("status", "suspended")
    .order("reviewed_at", { referencedTable: "review_history", ascending: false })
    .limit(1, { referencedTable: "review_history" });
  if (error) throw new Error(`Mots acquis illisibles : ${error.message}`);
  const known = setAsideRows.parse(data).filter(({ review_history: [last] }) => last?.rating === "easy");
  return new Set(known.map(({ word_id }) => word_id));
});

/** Une page du catalogue, dans l'ordre d'apprentissage. */
export async function getCatalog(filters: CatalogFilters) {
  await requireUser();
  const known = await getKnownWords();
  const supabase = await createClient();
  let query = supabase
    .from("vocabulary_catalog")
    .select("id, lemma, word_class, kind, cefr_level, is_personal, translation_fr, learning_status", {
      count: "exact",
    });

  if (filters.list === "suivis") query = query.eq("learning_status", "learning");
  if (filters.list === "acquis") {
    query = query.or(["learning_status.eq.acquired", ...(known.size ? [`id.in.(${[...known].join()})`] : [])].join());
  }
  if (filters.list === "perso") query = query.eq("is_personal", true);
  if (filters.level) query = query.eq("cefr_level", filters.level);
  if (filters.frequency) query = query.eq("frequency_band", filters.frequency);
  if (normalizeSearch(filters.search)) query = query.like("search_text", searchPattern(filters.search));
  const category = CATEGORIES.find(({ value }) => value === filters.category)?.filter;
  if (category?.column === "categories") query = query.contains("categories", [category.value]);
  else if (category) query = query.eq(category.column, category.value);

  const start = (filters.page - 1) * PAGE_SIZE;
  const { data, error, count } = await query
    .order("learning_rank", { ascending: true, nullsFirst: false })
    .order("lemma")
    .order("id")
    .range(start, start + PAGE_SIZE - 1);
  // PGRST103 : page au-delà de la fin, par exemple après avoir retiré des mots.
  if (error && error.code !== "PGRST103") throw new Error(`Catalogue illisible : ${error.message}`);
  const words = catalogRows
    .parse(data ?? [])
    .map((word) => (known.has(word.id) ? { ...word, learning_status: "acquired" as const } : word));
  return { words, total: count ?? 0 };
}

const source = z.object({ name: z.string(), url: z.string().nullable(), license: z.string(), description: z.string().nullable() });

const wordRow = z.object({
  id: z.string(),
  owner_id: z.string().nullable(),
  lemma: z.string(),
  word_class: wordClass,
  kind: z.enum(WORD_KINDS),
  cefr_level: z.enum(CEFR_LEVELS).nullable(),
  register: z.enum(Object.keys(REGISTERS) as [keyof typeof REGISTERS]),
  learning_rank: z.number().nullable(),
  level_source: source.nullable(),
  vocabulary_pronunciations: z.array(
    z.object({ accent, ipa: z.string(), spelling: z.string().nullable(), source: source.nullable() }),
  ),
  vocabulary_frequencies: z.array(
    z.object({ rank: z.number().nullable(), per_million: z.number().nullable(), source }),
  ),
  vocabulary_senses: z.array(
    z.object({
      id: z.string(),
      position: z.number(),
      translation_fr: z.string(),
      alternative_translations: z.array(z.string()),
      definition_en: z.string().nullable(),
      explanation_fr: z.string().nullable(),
      usage_fr: z.string().nullable(),
      grammar_fr: z.string().nullable(),
      common_mistakes_fr: z.string().nullable(),
      regions: z.array(accent),
      source: source.nullable(),
      vocabulary_examples: z.array(
        z.object({ position: z.number(), text_en: z.string(), text_fr: z.string() }),
      ),
      word_associations: z.array(
        z.object({
          kind: z.enum(["collocation", "synonym", "antonym", "expression"]),
          text_en: z.string(),
          text_fr: z.string().nullable(),
        }),
      ),
    }),
  ),
  user_vocabulary: z.array(z.object({ status: learningStatus })),
});

const SOURCE_FIELDS = "(name, url, license, description)";
const SOURCE = `source:vocabulary_sources ${SOURCE_FIELDS}`;

/** Fiche complète d'un mot visible par l'utilisateur. */
export const getWord = cache(async (id: string) => {
  await requireUser();
  if (!z.uuid().safeParse(id).success) notFound();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("vocabulary_words")
    .select(
      `id, owner_id, lemma, word_class, kind, cefr_level, register, learning_rank,
       level_source:vocabulary_sources!cefr_source_id ${SOURCE_FIELDS},
       vocabulary_pronunciations (accent, ipa, spelling, ${SOURCE}),
       vocabulary_frequencies (rank, per_million, ${SOURCE}),
       vocabulary_senses (
         id, position, translation_fr, alternative_translations, definition_en, explanation_fr,
         usage_fr, grammar_fr, common_mistakes_fr, regions, ${SOURCE},
         vocabulary_examples (position, text_en, text_fr),
         word_associations (kind, text_en, text_fr)
       ),
       user_vocabulary (status)`,
    )
    .eq("id", id)
    .order("accent", { referencedTable: "vocabulary_pronunciations" })
    .order("rank", { referencedTable: "vocabulary_frequencies" })
    .order("position", { referencedTable: "vocabulary_senses" })
    .order("position", { referencedTable: "vocabulary_senses.vocabulary_examples" })
    .maybeSingle();
  if (error) throw new Error(`Fiche illisible : ${error.message}`);
  if (!data) notFound();

  const row = wordRow.parse(data);
  const status = row.user_vocabulary[0]?.status ?? null;
  return {
    ...row,
    isPersonal: row.owner_id !== null,
    isFollowed: status !== null && status !== "suspended",
    isKnown: (await getKnownWords()).has(row.id),
  };
});
export type Word = Awaited<ReturnType<typeof getWord>>;

const wordLink = z.object({ id: z.string(), lemma: z.string() });

/** Mot suivant dans l'ordre d'apprentissage. */
export async function getNextWord(rank: number) {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("vocabulary_catalog")
    .select("id, lemma")
    .gt("learning_rank", rank)
    .order("learning_rank")
    .limit(1)
    .maybeSingle();
  if (error) throw new Error(`Mot suivant illisible : ${error.message}`);
  return data ? wordLink.parse(data) : null;
}

/** Mot du catalogue commun qui s'écrit de la même façon, sans tenir compte des majuscules. */
export async function findInCatalog(lemma: string) {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("vocabulary_catalog")
    .select("id, lemma")
    .eq("is_personal", false)
    .ilike("lemma", lemma.replace(/[\\%_]/g, "\\$&"))
    .limit(1)
    .maybeSingle();
  if (error) throw new Error(`Catalogue illisible : ${error.message}`);
  return data ? wordLink.parse(data) : null;
}
