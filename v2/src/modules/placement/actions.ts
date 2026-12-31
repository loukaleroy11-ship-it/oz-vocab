"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";

const failed = (message: string): FormState => ({ status: "error", message });
const NOT_CURRENT_QUESTION = "22023";

export async function startPlacement(): Promise<FormState> {
  await requireUser();
  const supabase = await createClient();
  const { error } = await supabase.rpc("start_placement_test");
  if (error) return failed("Le test n'a pas pu démarrer. Vérifie ta connexion et réessaie.");
  revalidatePath("/placement");
  redirect("/placement");
}

export async function answerQuestion(_: FormState, formData: FormData): Promise<FormState> {
  await requireUser();
  const parsed = z
    .object({
      question: z.uuid(),
      choice: z.union([z.literal("unknown").transform(() => null), z.coerce.number().int().min(0).max(3)]),
    })
    .safeParse({ question: formData.get("question"), choice: formData.get("choice") ?? undefined });
  if (!parsed.success) return failed("Choisis une réponse.");

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("answer_placement_question", parsed.data);
  // Test repris dans un autre onglet : on affiche simplement la question en cours.
  if (error && error.code !== NOT_CURRENT_QUESTION) {
    return failed("Ta réponse n'a pas été enregistrée. Vérifie ta connexion et réessaie.");
  }
  if (data === true) {
    revalidatePath("/dashboard");
    redirect("/placement/result");
  }
  revalidatePath("/placement");
  return { status: "success" };
}
