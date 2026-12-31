"use client";

import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { newPasswordSchema, PASSWORD_MIN_LENGTH } from "./schema";
import { useAuthForm } from "./use-auth-form";

export function ResetPasswordForm() {
  const form = useAuthForm(newPasswordSchema, async (supabase, { password }) => {
    const result = await supabase.auth.updateUser({ password });
    if (!result.error) {
      // Déconnecte les autres appareils, au cas où l'ancien mot de passe aurait fuité.
      await supabase.auth.signOut({ scope: "others" });
      openFresh("/dashboard");
    }
    return result;
  });

  return (
    <form method="post" noValidate onSubmit={form.onSubmit} className="space-y-5">
      {form.message && <Notice tone="error">{form.message}</Notice>}
      <Field
        label="Nouveau mot de passe"
        name="password"
        type="password"
        autoComplete="new-password"
        hint={`${PASSWORD_MIN_LENGTH} caractères minimum.`}
        error={form.fieldErrors.password}
      />
      <Button type="submit" className="w-full" disabled={!form.ready} pending={form.pending}>
        Enregistrer
      </Button>
    </form>
  );
}
