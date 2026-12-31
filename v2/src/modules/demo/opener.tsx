"use client";

import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { openFresh } from "@/lib/open-fresh";
import { createClient } from "@/lib/supabase/client";
import { prepareDemo } from "./actions";

/** Efface l'ancienne démonstration s'il y en a une, puis en ouvre une neuve. Un vrai compte n'est jamais modifié. */
async function openDemo() {
  const supabase = createClient();
  const { data } = await supabase.auth.getUser();
  if (data.user?.is_anonymous) await supabase.rpc("delete_own_account");
  if (data.user) await supabase.auth.signOut({ scope: "local" });
  const { error } = await supabase.auth.signInAnonymously();
  return !error && (await prepareDemo(Intl.DateTimeFormat().resolvedOptions().timeZone));
}

export function DemoOpener({ destination }: { destination: string }) {
  const [hasFailed, setHasFailed] = useState(false);
  const isStarted = useRef(false);

  const start = async () => {
    const isReady = await openDemo().catch(() => false);
    if (isReady) openFresh(destination);
    else setHasFailed(true);
  };
  useEffect(() => {
    // En développement, React lance deux fois chaque effet : une seule démonstration suffit.
    if (isStarted.current) return;
    isStarted.current = true;
    void start();
    // La page d'arrivée ne change pas pendant la préparation.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  if (!hasFailed) {
    return (
      <p role="status" className="text-xl">
        Préparation de ta démonstration…
      </p>
    );
  }
  return (
    <div className="space-y-4">
      <Notice tone="error">La démonstration ne s&apos;est pas ouverte. Vérifie ta connexion et réessaie.</Notice>
      <Button
        onClick={() => {
          setHasFailed(false);
          void start();
        }}
      >
        Réessayer
      </Button>
    </div>
  );
}
