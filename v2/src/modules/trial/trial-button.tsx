"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { openFresh } from "@/lib/open-fresh";
import { createClient } from "@/lib/supabase/client";

/**
 * Ouvre un essai depuis le navigateur : la limite de Supabase s'applique ainsi
 * à l'adresse IP de chaque visiteur.
 */
export function TrialButton() {
  const [ready, setReady] = useState(false);
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState<string>();

  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => setReady(true), []);

  async function start() {
    setPending(true);
    setMessage(undefined);
    try {
      const { error } = await createClient().auth.signInAnonymously();
      if (!error) return openFresh("/onboarding");
    } catch {
      // Même réponse pour une coupure de connexion que pour un refus.
    }
    setMessage("L'essai ne s'est pas ouvert. Vérifie ta connexion, ou réessaie un peu plus tard.");
    setPending(false);
  }

  return (
    <div className="max-w-md space-y-3">
      <Button variant="secondary" onClick={start} disabled={!ready} pending={pending}>
        Essayer sans compte
      </Button>
      {message && <Notice tone="error">{message}</Notice>}
    </div>
  );
}
