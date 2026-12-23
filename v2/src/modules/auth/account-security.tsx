"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { changePasswordSchema, deleteAccountSchema, PASSWORD_MIN_LENGTH } from "./schema";
import { useAuthForm } from "./use-auth-form";

export function ChangePasswordForm({ email }: { email: string }) {
  const [saved, setSaved] = useState(false);
  const form = useAuthForm(changePasswordSchema, async (supabase, values) => {
    setSaved(false);
    const check = await supabase.auth.signInWithPassword({ email, password: values.currentPassword });
    if (check.error) return wrongPassword(check.error);
    const result = await supabase.auth.updateUser({ password: values.password });
    if (!result.error) {
      await supabase.auth.signOut({ scope: "others" });
      setSaved(true);
    }
    return result;
  });

  return (
    <form method="post" noValidate onSubmit={form.onSubmit} className="max-w-md space-y-5">
      {form.message && <Notice tone="error">{form.message}</Notice>}
      {saved && (
        <Notice tone="success">Mot de passe changé. Tes autres appareils sont déconnectés.</Notice>
      )}
      <input type="email" name="username" autoComplete="username" value={email} readOnly hidden />
      <Field
        label="Mot de passe actuel"
        name="currentPassword"
        type="password"
        autoComplete="current-password"
        error={form.fieldErrors.currentPassword}
      />
      <Field
        label="Nouveau mot de passe"
        name="password"
        type="password"
        autoComplete="new-password"
        hint={`${PASSWORD_MIN_LENGTH} caractères minimum.`}
        error={form.fieldErrors.password}
      />
      <Button type="submit" variant="secondary" disabled={!form.ready} pending={form.pending}>
        Changer le mot de passe
      </Button>
    </form>
  );
}

export function DeleteAccount({ email }: { email: string }) {
  const [open, setOpen] = useState(false);
  const form = useAuthForm(deleteAccountSchema, async (supabase, { password }) => {
    const check = await supabase.auth.signInWithPassword({ email, password });
    if (check.error) return wrongPassword(check.error);
    const result = await supabase.rpc("delete_own_account");
    if (!result.error) {
      await supabase.auth.signOut({ scope: "local" });
      openFresh("/");
    }
    return result;
  });

  if (!open) {
    return (
      <Button variant="danger" onClick={() => setOpen(true)}>
        Supprimer mon compte
      </Button>
    );
  }

  return (
    <form method="post" noValidate onSubmit={form.onSubmit} className="max-w-md space-y-5">
      <p>
        Ton compte et toute ta progression seront effacés <strong>définitivement</strong>. Pense à
        télécharger tes données avant si tu veux les garder.
      </p>
      {form.message && <Notice tone="error">{form.message}</Notice>}
      <Field
        label="Confirme avec ton mot de passe"
        name="password"
        type="password"
        autoComplete="current-password"
        error={form.fieldErrors.password}
      />
      <div className="flex flex-wrap gap-3">
        <Button type="submit" variant="danger" disabled={!form.ready} pending={form.pending}>
          Supprimer définitivement
        </Button>
        <Button type="button" variant="secondary" onClick={() => setOpen(false)}>
          Annuler
        </Button>
      </div>
    </form>
  );
}

/** Ici, l'e-mail est connu : seul le mot de passe peut être faux. */
function wrongPassword(error: { code?: string }) {
  return { error: error.code === "invalid_credentials" ? { code: "wrong_password" } : error };
}
