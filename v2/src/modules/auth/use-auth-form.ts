"use client";

import { useEffect, useState, type FormEvent } from "react";
import type { z } from "zod";
import type { SupabaseClient } from "@supabase/supabase-js";
import { toFieldErrors } from "@/lib/form-state";
import { createClient } from "@/lib/supabase/client";
import { authErrorMessage } from "./errors";

type AuthResult = { error: { code?: string } | null };

/**
 * Formulaires d'authentification. Ils appellent Supabase depuis le navigateur :
 * les limites de tentatives s'appliquent ainsi à l'adresse IP de chaque visiteur,
 * et non à celle, unique, de notre serveur.
 */
export function useAuthForm<Schema extends z.ZodObject>(
  schema: Schema,
  submit: (supabase: SupabaseClient, values: z.output<Schema>) => Promise<AuthResult>,
) {
  const [ready, setReady] = useState(false);
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState<string>();
  const [fieldErrors, setFieldErrors] = useState<Record<string, string>>({});

  // Le bouton reste inactif tant que la page n'est pas prête : un envoi trop
  // rapide partirait sans passer par le code ci-dessous.
  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => setReady(true), []);

  async function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const parsed = schema.safeParse(Object.fromEntries(new FormData(event.currentTarget)));
    setMessage(undefined);
    setFieldErrors(parsed.success ? {} : toFieldErrors(parsed.error));
    if (!parsed.success) return;

    setPending(true);
    try {
      const { error } = await submit(createClient(), parsed.data);
      if (error) setMessage(authErrorMessage(error));
    } catch {
      setMessage(authErrorMessage({}));
    }
    setPending(false);
  }

  return { ready, pending, message, fieldErrors, onSubmit };
}
