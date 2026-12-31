"use server";

import { headers } from "next/headers";
import { invalidState, type FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { feedbackSchema } from "./domain";

const LIMIT_REACHED = "54000";

export async function sendFeedback(_: FormState, formData: FormData): Promise<FormState> {
  await requireUser();
  const parsed = feedbackSchema.safeParse(Object.fromEntries(formData));
  if (!parsed.success) return invalidState(parsed.error);

  const supabase = await createClient();
  const { error } = await supabase.rpc("send_feedback", {
    ...parsed.data,
    device: (await headers()).get("user-agent") ?? "",
  });
  if (!error) return { status: "success", message: "Merci ! Ton avis est bien envoyé." };
  return {
    status: "error",
    message:
      error.code === LIMIT_REACHED
        ? "Tu as déjà envoyé 20 avis aujourd'hui. Réessaie demain."
        : "L'envoi a échoué. Ton texte est toujours là : réessaie dans un instant.",
  };
}
