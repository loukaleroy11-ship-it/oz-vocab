"use server";

import { redirect } from "next/navigation";
import { z } from "zod";
import type { FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { EXERCISES, RATINGS, type Rating } from "./domain";

export async function startReview(): Promise<FormState> {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("start_review_session");
  if (error) return { status: "error", message: "La session n'a pas pu démarrer. Vérifie ta connexion et réessaie." };
  redirect(data ? "/review/session" : "/review");
}

const answerSchema = z.object({
  session: z.uuid(),
  word: z.uuid(),
  rating: z.enum(RATINGS.map(({ value }) => value) as [Rating, ...Rating[]]),
  exercise: z.enum(EXERCISES),
  correct: z.boolean().nullable(),
  response_ms: z.number().int().min(0),
  operation: z.uuid(),
});
export type ReviewAnswer = z.infer<typeof answerSchema>;

/**
 * Enregistre une réponse. La page n'est pas rechargée : la session continue dans le navigateur.
 * « unavailable » : le mot a été retiré ou la session terminée depuis un autre onglet.
 */
export async function submitReview(answer: ReviewAnswer): Promise<"saved" | "unavailable" | "failed"> {
  await requireUser();
  const parsed = answerSchema.safeParse(answer);
  if (!parsed.success) return "failed";
  const supabase = await createClient();
  const { error } = await supabase.rpc("submit_review", parsed.data);
  if (!error) return "saved";
  return error.code === "P0002" ? "unavailable" : "failed";
}
