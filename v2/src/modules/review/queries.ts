import "server-only";
import { notFound } from "next/navigation";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { ACCENT_LABELS, WORD_CLASSES, WORD_KINDS, type Accent, type WordClass } from "@/modules/vocabulary/domain";
import { RATINGS, type Rating } from "./domain";

const overviewRow = z.object({
  open_remaining: z.number(),
  due: z.number(),
  new: z.number(),
  session_size: z.number(),
  upcoming: z.array(z.object({ day: z.string(), count: z.number() })),
});

/** Ce qui attend l'utilisateur, sans rien modifier. */
export async function getReviewOverview() {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("review_overview");
  if (error) throw new Error(`Révisions illisibles : ${error.message}`);
  return overviewRow.parse(data);
}

const rating = z.enum(RATINGS.map(({ value }) => value) as [Rating, ...Rating[]]);
const accent = z.enum(Object.keys(ACCENT_LABELS) as [Accent, ...Accent[]]);

const sessionRow = z.object({
  id: z.string(),
  total: z.number(),
  items: z.array(
    z.object({
      id: z.string(),
      word_id: z.string(),
      lemma: z.string(),
      kind: z.enum(WORD_KINDS),
      word_class: z.enum(WORD_CLASSES.map(({ value }) => value) as [WordClass, ...WordClass[]]),
      phase: z.enum(["initial", "adaptive", "relearning"]),
      step: z.number(),
      repetitions: z.number(),
      translation: z.string(),
      alternatives: z.array(z.string()),
      definition: z.string().nullable(),
      explanation: z.string().nullable(),
      examples: z.array(z.object({ en: z.string(), fr: z.string() })),
      pronunciations: z.array(z.object({ accent, ipa: z.string(), spelling: z.string().nullable() })),
      others: z.array(z.object({ lemma: z.string(), translation: z.string() })),
      intervals: z.record(rating, z.number()),
    }),
  ),
});
export type ReviewSession = z.infer<typeof sessionRow>;

/** Session en cours avec les mots encore sans réponse, ou null. */
export async function getCurrentSession() {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("current_review_session");
  if (error) throw new Error(`Session illisible : ${error.message}`);
  return sessionRow.nullable().parse(data);
}

const summaryRow = z.object({
  completed_at: z.string().nullable(),
  duration_seconds: z.number().nullable(),
  review_history: z.array(
    z.object({
      rating,
      answered_correctly: z.boolean().nullable(),
      user_vocabulary: z.object({
        status: z.string(),
        vocabulary_words: z.object({ id: z.string(), lemma: z.string() }),
      }),
    }),
  ),
});

/** Bilan d'une session terminée. */
export async function getSummary(id: string) {
  await requireUser();
  if (!z.uuid().safeParse(id).success) notFound();
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("review_sessions")
    .select(
      `completed_at, duration_seconds,
       review_history (rating, answered_correctly, user_vocabulary (status, vocabulary_words (id, lemma)))`,
    )
    .eq("id", id)
    .order("reviewed_at", { referencedTable: "review_history" })
    .maybeSingle();
  if (error) throw new Error(`Bilan illisible : ${error.message}`);
  if (!data) notFound();
  const row = summaryRow.parse(data);
  if (row.completed_at === null) return null;
  const wordsRated = (wanted: Rating) =>
    row.review_history
      .filter((answer) => answer.rating === wanted)
      .map((answer) => answer.user_vocabulary.vocabulary_words);
  return {
    seconds: row.duration_seconds ?? 0,
    reviewed: row.review_history.length,
    checked: row.review_history.filter((answer) => answer.answered_correctly !== null).length,
    correct: row.review_history.filter((answer) => answer.answered_correctly).length,
    hard: wordsRated("hard"),
    again: wordsRated("again"),
    known: row.review_history
      .filter((answer) => answer.rating === "easy" && answer.user_vocabulary.status === "suspended")
      .map((answer) => answer.user_vocabulary.vocabulary_words),
  };
}

/** Vrai si une session de révision est déjà terminée aujourd'hui, dans le fuseau de l'utilisateur. */
export async function hasFinishedToday() {
  const user = await requireUser();
  const supabase = await createClient();
  const [statistics, activity] = await Promise.all([
    supabase.from("user_statistics").select("today").eq("user_id", user.id).single(),
    supabase
      .from("daily_activity")
      .select("day")
      .eq("user_id", user.id)
      .gt("review_sessions", 0)
      .order("day", { ascending: false })
      .limit(1)
      .maybeSingle(),
  ]);
  const error = statistics.error ?? activity.error;
  if (error) throw new Error(`Activité du jour illisible : ${error.message}`);
  return activity.data !== null && activity.data.day === statistics.data?.today;
}

/** Prochaine date de révision, tous mots confondus ou pour un seul mot. */
export async function getNextReview(wordId?: string) {
  await requireUser();
  const supabase = await createClient();
  let query = supabase
    .from("review_schedule")
    .select("due_at, user_vocabulary!inner (status, word_id)")
    .neq("user_vocabulary.status", "suspended");
  if (wordId) query = query.eq("user_vocabulary.word_id", wordId);
  const { data, error } = await query.order("due_at").limit(1).maybeSingle();
  if (error) throw new Error(`Prochaine révision illisible : ${error.message}`);
  return data ? new Date(z.object({ due_at: z.string() }).parse(data).due_at) : null;
}
