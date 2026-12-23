"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { invalidState, type FormState } from "@/lib/form-state";
import { requireUser } from "@/lib/session";
import { createClient } from "@/lib/supabase/server";
import { findInCatalog } from "./queries";
import { personalWordSchema } from "./schema";

const DUPLICATE = "23505";
const LIMIT_REACHED = "54000";
const failed = (message: string): FormState => ({ status: "error", message });
const RETRY = "L'enregistrement a échoué. Vérifie ta connexion et réessaie.";

function refresh() {
  revalidatePath("/vocabulary", "layout");
  revalidatePath("/dashboard");
}

export async function toggleWord(_: FormState, formData: FormData): Promise<FormState> {
  await requireUser();
  const parsed = z
    .object({ id: z.uuid(), follow: z.enum(["oui", "non"]) })
    .safeParse({ id: formData.get("id"), follow: formData.get("follow") });
  if (!parsed.success) return failed(RETRY);

  const supabase = await createClient();
  const { error } = await supabase.rpc(parsed.data.follow === "oui" ? "start_word" : "stop_word", {
    target: parsed.data.id,
  });
  if (error) return failed(RETRY);
  refresh();
  return { status: "success" };
}

export async function savePersonalWord(_: FormState, formData: FormData): Promise<FormState> {
  await requireUser();
  const target = z.uuid().nullable().safeParse(formData.get("id"));
  const parsed = personalWordSchema.safeParse(
    Object.fromEntries(
      ["lemma", "wordClass", "translation", "definition", "note", "exampleEn", "exampleFr"].map((name) => [
        name,
        formData.get(name) ?? "",
      ]),
    ),
  );
  if (!parsed.success) return invalidState(parsed.error);
  if (!target.success) return failed(RETRY);
  const word = parsed.data;

  const supabase = await createClient();
  if (!target.data && formData.get("confirm") !== "oui") {
    const existing = await findInCatalog(word.lemma);
    if (existing) {
      return {
        status: "error",
        message: `« ${existing.lemma} » a déjà une fiche complète dans le catalogue.`,
        link: { href: `/vocabulary/${existing.id}`, label: "Voir la fiche" },
      };
    }
  }

  const { data, error } = await supabase.rpc("save_personal_word", {
    lemma: word.lemma,
    word_class: word.wordClass,
    translation: word.translation,
    alternatives: word.alternatives,
    definition: word.definition,
    note: word.note,
    example_en: word.exampleEn,
    example_fr: word.exampleFr,
    target: target.data,
  });
  if (error?.code === DUPLICATE) {
    return {
      status: "error",
      message: "Vérifie les champs signalés.",
      fieldErrors: { lemma: "Tu as déjà ajouté ce mot avec cette nature." },
    };
  }
  if (error?.code === LIMIT_REACHED) return failed("Tu as atteint la limite de 5 000 mots personnels.");
  if (error) return failed(RETRY);
  refresh();
  redirect(`/vocabulary/${z.uuid().parse(data)}`);
}

export async function deletePersonalWord(_: FormState, formData: FormData): Promise<FormState> {
  await requireUser();
  const id = z.uuid().safeParse(formData.get("id"));
  if (!id.success) return failed(RETRY);
  const supabase = await createClient();
  const { error } = await supabase.rpc("delete_personal_word", { target: id.data });
  if (error) return failed("La suppression a échoué. Vérifie ta connexion et réessaie.");
  refresh();
  redirect("/vocabulary?liste=perso");
}
