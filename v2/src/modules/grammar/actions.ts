"use server";

import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import type { Correction } from "./domain";

const answerSchema = z.object({
  exercise: z.uuid(),
  answer: z.string().max(300),
  series: z.uuid(),
  response_ms: z.number().int().min(0),
  operation: z.uuid(),
});

const correctionRow = z.object({ correct: z.boolean(), expected: z.string(), explanation: z.string() });

/** Envoie une réponse et reçoit sa correction, ou null si l'envoi a échoué. */
export async function answerExercise(answer: z.infer<typeof answerSchema>): Promise<Correction | null> {
  await requireUser();
  const parsed = answerSchema.safeParse(answer);
  if (!parsed.success) return null;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("answer_grammar_exercise", parsed.data);
  return error ? null : correctionRow.parse(data);
}
