"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { openFresh } from "@/lib/open-fresh";
import { Notice } from "@/components/ui/notice";
import { createClient } from "@/lib/supabase/client";
import { TextLink } from "./auth-card";
import { authErrorMessage } from "./errors";

export type LinkType = "email" | "email_change" | "recovery";

/**
 * Valide un lien reçu par e-mail. Un bouton est nécessaire : certaines
 * messageries ouvrent les liens à l'avance, ce qui les userait avant l'utilisateur.
 */
export function ConfirmLink({ tokenHash, type }: { tokenHash: string; type: LinkType }) {
  const [error, setError] = useState<string>();
  const [pending, setPending] = useState(false);

  async function confirm() {
    setPending(true);
    const result = await createClient().auth.verifyOtp({ token_hash: tokenHash, type });
    if (result.error) {
      setError(authErrorMessage(result.error));
      setPending(false);
      return;
    }
    openFresh(type === "recovery" ? "/reset-password" : "/onboarding");
  }

  if (error) {
    return (
      <div className="space-y-5">
        <Notice tone="error">{error}</Notice>
        {type === "recovery" ? (
          <TextLink href="/forgot-password">Demander un nouveau lien</TextLink>
        ) : (
          <p>
            Ton compte est peut-être déjà confirmé. <TextLink href="/login">Se connecter</TextLink>
          </p>
        )}
      </div>
    );
  }

  return (
    <Button onClick={confirm} pending={pending} className="w-full">
      {type === "recovery" ? "Choisir un mot de passe" : "Activer mon compte"}
    </Button>
  );
}
