import "server-only";
import { notFound } from "next/navigation";
import { z } from "zod";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { FEEDBACK_KINDS } from "./domain";

const FORBIDDEN = "42501";

const feedbackRows = z.array(
  z.object({
    id: z.string(),
    author: z.string().nullable(),
    kind: z.enum(FEEDBACK_KINDS.map(({ value }) => value)),
    message: z.string(),
    page: z.string().nullable(),
    device: z.string().nullable(),
    created_at: z.string(),
  }),
);

/** Tous les avis, du plus récent au plus ancien. Page introuvable hors administration. */
export async function getAllFeedback() {
  await requireUser();
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("list_feedback");
  if (error?.code === FORBIDDEN) notFound();
  if (error) throw new Error(`Lecture des avis impossible : ${error.message}`);
  return feedbackRows.parse(data);
}

export async function isAdmin() {
  const user = await requireUser();
  const supabase = await createClient();
  const { data } = await supabase
    .from("user_roles")
    .select("role")
    .eq("user_id", user.id)
    .eq("role", "admin")
    .maybeSingle();
  return data !== null;
}
