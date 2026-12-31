import type { z } from "zod";

export type FormState = {
  status: "idle" | "success" | "error";
  message?: string;
  fieldErrors?: Record<string, string>;
  /** Page à proposer avec le message, par exemple une fiche qui existe déjà. */
  link?: { href: string; label: string };
};

export const idleState: FormState = { status: "idle" };

/** Transforme les erreurs de validation en un message par champ. */
export function toFieldErrors(error: z.ZodError): Record<string, string> {
  const errors: Record<string, string> = {};
  for (const issue of error.issues) {
    const key = String(issue.path[0] ?? "form");
    errors[key] ??= issue.message;
  }
  return errors;
}

export function invalidState(error: z.ZodError): FormState {
  return {
    status: "error",
    message: "Vérifie les champs signalés.",
    fieldErrors: toFieldErrors(error),
  };
}
