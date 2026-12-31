"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { TextLink } from "./auth-card";
import { authErrorMessage } from "./errors";
import { PASSWORD_MIN_LENGTH, signupSchema } from "./schema";
import { createClient } from "@/lib/supabase/client";
import { useAuthForm } from "./use-auth-form";

/** Pendant un essai, le compte anonyme reçoit un e-mail et un mot de passe : la progression suit. */
export function SignupForm({ isTrial }: { isTrial: boolean }) {
  const [sentTo, setSentTo] = useState<string>();
  const form = useAuthForm(signupSchema, async (supabase, values) => {
    const emailRedirectTo = `${window.location.origin}/auth/callback`;
    if (isTrial) {
      const result = await supabase.auth.updateUser(values, { emailRedirectTo });
      if (result.data.user?.is_anonymous === false) {
        await supabase.auth.refreshSession();
        openFresh("/dashboard");
      } else if (!result.error) setSentTo(values.email);
      return result;
    }
    const result = await supabase.auth.signUp({
      ...values,
      options: { emailRedirectTo },
    });
    if (result.data.session) openFresh("/onboarding");
    else if (!result.error) setSentTo(values.email);
    return result;
  });

  // L'adresse a pu être confirmée dans un autre navigateur : cet appareil l'apprend ici.
  useEffect(() => {
    if (!isTrial) return;
    void createClient()
      .auth.refreshSession()
      .then(({ data }) => {
        if (data.user && !data.user.is_anonymous) openFresh("/dashboard");
      });
  }, [isTrial]);

  if (sentTo) return <CheckInbox email={sentTo} type={isTrial ? "email_change" : "signup"} />;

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

function CheckInbox({ email, type }: { email: string; type: "signup" | "email_change" }) {
  const [resend, setResend] = useState<{ tone: "success" | "error"; text: string }>();
  const [pending, setPending] = useState(false);

  async function sendAgain() {
    setPending(true);
    const { error } = await createClient().auth.resend({ type, email });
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
