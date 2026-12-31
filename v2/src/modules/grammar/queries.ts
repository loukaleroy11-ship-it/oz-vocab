import "server-only";
import { notFound } from "next/navigation";
import { cache } from "react";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { CEFR_LEVELS } from "@/modules/dashboard/domain";
import { SECTIONS, type SectionName } from "./domain";
import orderTranslations from "./order-translations.json";

const level = z.enum(CEFR_LEVELS);
const section = z.enum(SECTIONS.map(({ value }) => value) as [SectionName, ...SectionName[]]);

const progressRows = z.array(
  z.object({
    slug: z.string(),
    title_fr: z.string(),
    title_en: z.string(),
    cefr_level: level,
    section,
    exercises: z.number(),
    attempted: z.number(),
    correct: z.number(),
  }),
);

/** Toutes les leçons dans l'ordre du parcours, avec les résultats de l'utilisateur. */
export async function getLessons() {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("grammar_progress")
    .select("slug, title_fr, title_en, cefr_level, section, exercises, attempted, correct")
    .order("position");
  if (error) throw new Error(`Leçons illisibles : ${error.message}`);
  return progressRows.parse(data);
}

/** Niveau de grammaire estimé, s'il existe. */
export async function getGrammarLevel() {
  const user = await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("skill_assessments")
    .select("cefr_level")
    .eq("user_id", user.id)
    .eq("skill", "grammar")
    .order("assessed_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw new Error(`Niveau illisible : ${error.message}`);
  return data ? level.parse(data.cefr_level) : undefined;
}

const pairs = z.array(z.object({ text: z.string(), example: z.string() }));
const lessonRow = z.object({
  slug: z.string(),
  title_fr: z.string(),
  title_en: z.string(),
  cefr_level: level,
  content: z.object({
    section,
    explanation_fr: z.string(),
    explanation_en: z.string(),
    affirmative: pairs,
    negative: pairs,
    question: pairs,
    uses: pairs,
    rules: pairs,
    markers: z.array(z.string()),
    examples: z.array(z.object({ en: z.string(), fr: z.string() })),
    mistakes: z.array(z.object({ wrong: z.string(), right: z.string(), why: z.string() })),
  }),
});
export type Lesson = z.infer<typeof lessonRow>;

export const getLesson = cache(async (slug: string) => {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("grammar_lessons")
    .select("slug, title_fr, title_en, cefr_level, content")
    .eq("slug", slug)
    .eq("status", "published")
    .maybeSingle();
  if (error) throw new Error(`Leçon illisible : ${error.message}`);
  if (!data) notFound();
  return lessonRow.parse(data);
});

const exerciseRows = z.array(
  z.object({
    id: z.string(),
    type: z.enum(["choice", "write", "order"]),
    prompt: z.object({
      instruction: z.string(),
      question: z.string().nullable(),
      options: z.array(z.string()),
      end: z.string().optional(),
    }),
  }),
);

/** Prochaine série d'exercices d'une leçon, sans les réponses. */
export async function getSeries(slug: string) {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("grammar_series", { lesson: slug });
  if (error) throw new Error(`Exercices illisibles : ${error.message}`);
  const translations: Partial<Record<string, string>> = orderTranslations;
  return exerciseRows.parse(data).map((exercise) => ({ ...exercise, translation: translations[exercise.id] }));
}

const verbRows = z.array(
  z.object({
    base_form: z.string(),
    past_simple: z.array(z.string()),
    past_participle: z.array(z.string()),
    translation_fr: z.string(),
  }),
);
export type IrregularVerb = z.infer<typeof verbRows>[number];

export async function getIrregularVerbs() {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("irregular_verbs")
    .select("base_form, past_simple, past_participle, translation_fr")
    .eq("status", "published")
    .order("position");
  if (error) throw new Error(`Verbes illisibles : ${error.message}`);
  return verbRows.parse(data);
}
