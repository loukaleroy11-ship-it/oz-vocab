"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { Notice } from "@/components/ui/notice";
import { emailSchema } from "./schema";
import { useAuthForm } from "./use-auth-form";

export function ForgotPasswordForm() {
  const [sentTo, setSentTo] = useState<string>();
  const form = useAuthForm(emailSchema, async (supabase, { email }) => {
    const result = await supabase.auth.resetPasswordForEmail(email, {
      redirectTo: `${window.location.origin}/auth/callback?next=/reset-password`,
    });
    if (!result.error) setSentTo(email);
    return result;
  });

  if (sentTo) {
    return (
      <Notice tone="success">
        <p className="font-semibold">Ouvre ta boîte mail</p>
        {/* Formulation neutre : ne révèle pas si un compte existe. */}
        <p className="mt-1 break-words">
          Si un compte existe pour {sentTo}, tu vas recevoir un lien pour choisir un nouveau mot de
          passe.
        </p>
      </Notice>
    );
  }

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
      <Button type="submit" className="w-full" disabled={!form.ready} pending={form.pending}>
        Recevoir le lien
      </Button>
    </form>
  );
}
