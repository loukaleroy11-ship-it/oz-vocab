"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { openFresh } from "@/lib/open-fresh";
import { createClient } from "@/lib/supabase/client";

/** Un essai n'a pas de mot de passe : une seconde confirmation suffit pour l'effacer. */
export function EndTrial() {
  const [open, setOpen] = useState(false);
  const [pending, setPending] = useState(false);
  const [failed, setFailed] = useState(false);

  async function erase() {
    setPending(true);
    setFailed(false);
    try {
      const supabase = createClient();
      // L'adresse a pu être confirmée ailleurs : ce serait alors un vrai compte, protégé par mot de passe.
      const { data } = await supabase.auth.refreshSession();
      if (data.user && !data.user.is_anonymous) return openFresh("/profile");
      const { error } = await supabase.rpc("delete_own_account");
      if (!error) {
        await supabase.auth.signOut({ scope: "local" });
        return openFresh("/");
      }
    } catch {
      // Traité comme un refus, juste en dessous.
    }
    setFailed(true);
    setPending(false);
  }

  if (!open) {
    return (
      <Button variant="danger" onClick={() => setOpen(true)}>
        Effacer mon essai
      </Button>
    );
  }
  return (
    <div className="max-w-md space-y-5">
      <p>
        Toute la progression de cet essai sera effacée <strong>définitivement</strong>.
      </p>
      {failed && (
        <Notice tone="error">L&apos;essai n&apos;a pas été effacé. Vérifie ta connexion et réessaie.</Notice>
      )}
      <div className="flex flex-wrap gap-3">
        <Button variant="danger" onClick={erase} pending={pending}>
          Effacer définitivement
        </Button>
        <Button variant="secondary" onClick={() => setOpen(false)}>
          Annuler
        </Button>
      </div>
    </div>
  );
}
