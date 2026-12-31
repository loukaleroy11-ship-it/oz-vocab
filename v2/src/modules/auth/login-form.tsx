"use client";

import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { TextLink } from "./auth-card";
import { loginSchema } from "./schema";
import { useAuthForm } from "./use-auth-form";

export function LoginForm({ next }: { next: string }) {
  const form = useAuthForm(loginSchema, async (supabase, values) => {
    const result = await supabase.auth.signInWithPassword(values);
    // Rechargement complet : aucune page gardée en mémoire avant la connexion.
    if (!result.error) openFresh(next);
    return result;
  });

  return (
    <form method="post" noValidate onSubmit={form.onSubmit} className="space-y-5">
      {form.message && <Notice tone="error">{form.message}</Notice>}
      <Field
        label="E-mail"
        name="email"
        type="email"
        autoComplete="email"
        inputMode="email"
        error={form.fieldErrors.email}
      />
      <Field
        label="Mot de passe"
        name="password"
        type="password"
        autoComplete="current-password"
        error={form.fieldErrors.password}
      />
      <Button type="submit" className="w-full" disabled={!form.ready} pending={form.pending}>
        Se connecter
      </Button>
      <p>
        <TextLink href="/forgot-password">Mot de passe oublié ?</TextLink>
      </p>
    </form>
  );
}
