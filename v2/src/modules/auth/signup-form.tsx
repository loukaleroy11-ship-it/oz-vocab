"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { TextLink } from "./auth-card";
import { authErrorMessage } from "./errors";
import { PASSWORD_MIN_LENGTH, signupSchema } from "./schema";
import { createClient } from "@/lib/supabase/client";
import { useAuthForm } from "./use-auth-form";

export function SignupForm() {
  const [sentTo, setSentTo] = useState<string>();
  const form = useAuthForm(signupSchema, async (supabase, values) => {
    const result = await supabase.auth.signUp({
      ...values,
      options: { emailRedirectTo: `${window.location.origin}/auth/callback` },
    });
    if (result.data.session) openFresh("/onboarding");
    else if (!result.error) setSentTo(values.email);
    return result;
  });

  if (sentTo) return <CheckInbox email={sentTo} />;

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
        autoComplete="new-password"
        hint={`${PASSWORD_MIN_LENGTH} caractères minimum. Une petite phrase marche très bien.`}
        error={form.fieldErrors.password}
      />
      <Button type="submit" className="w-full" disabled={!form.ready} pending={form.pending}>
        Créer mon compte
      </Button>
      <p className="text-base text-muted">
        Tes données servent uniquement à ton apprentissage.{" "}
        <TextLink href="/privacy">En savoir plus</TextLink>
      </p>
    </form>
  );
}

function CheckInbox({ email }: { email: string }) {
  const [resend, setResend] = useState<{ tone: "success" | "error"; text: string }>();
  const [pending, setPending] = useState(false);

  async function sendAgain() {
    setPending(true);
    const { error } = await createClient().auth.resend({ type: "signup", email });
    setResend(
      error
        ? { tone: "error", text: authErrorMessage(error) }
        : { tone: "success", text: "Nouvel e-mail envoyé." },
    );
    setPending(false);
  }

  return (
    <div className="space-y-5">
      <Notice tone="success">
        <p className="font-semibold">Ouvre ta boîte mail</p>
        <p className="mt-1 break-words">
          Un lien de confirmation part vers {email}. Si tu as déjà un compte avec cette adresse,{" "}
          <TextLink href="/login">connecte-toi</TextLink>.
        </p>
      </Notice>
      <p className="text-muted">Rien reçu après quelques minutes ? Regarde dans les indésirables.</p>
      {resend && <Notice tone={resend.tone}>{resend.text}</Notice>}
      <Button variant="secondary" onClick={sendAgain} pending={pending}>
        Renvoyer l&apos;e-mail
      </Button>
    </div>
  );
}
