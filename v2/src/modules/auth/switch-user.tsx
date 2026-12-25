"use client";

import { Users } from "lucide-react";
import Link from "next/link";
import { useState, useTransition } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { switchUser } from "./actions";

/**
 * Pour prêter l'appareil à une autre personne. Un compte se retrouve en se
 * reconnectant ; un essai sans compte serait perdu, donc on prévient avant.
 */
export function SwitchUser({ isTrial }: { isTrial: boolean }) {
  const [asking, setAsking] = useState(false);
  const [pending, startTransition] = useTransition();
  const leave = () => startTransition(() => switchUser());

  if (!asking) {
    return (
      <Button variant="secondary" pending={pending} onClick={isTrial ? () => setAsking(true) : leave}>
        <Users aria-hidden className="size-5" />
        Changer d&apos;utilisateur
      </Button>
    );
  }
  return (
    <div role="group" aria-label="Changer d'utilisateur" className="max-w-md basis-full space-y-4 rounded-2xl border border-line bg-surface p-5">
      <p>
        Cet essai n&apos;a pas de compte : si tu laisses la place, sa progression sera{" "}
        <strong>perdue</strong>. Crée ton compte d&apos;abord pour la garder.
      </p>
      <div className="flex flex-wrap gap-3">
        <Link href="/signup" className={buttonClass("primary")}>
          Créer mon compte
        </Link>
        <Button variant="danger" pending={pending} onClick={leave}>
          Continuer sans garder
        </Button>
        <Button variant="secondary" onClick={() => setAsking(false)}>
          Annuler
        </Button>
      </div>
    </div>
  );
}
