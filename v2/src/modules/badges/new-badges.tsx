"use client";

import Link from "next/link";
import { useEffect, useSyncExternalStore } from "react";
import { Petals } from "@/modules/play/petals";
import { BadgeIcon } from "./badge-list";
import type { Badge } from "./domain";

// Une clé par personne, car plusieurs comptes peuvent partager le même appareil.
const storageKey = (user: string) => `oz-badges-vus:${user}`;
const subscribe = () => () => {};

const read = (user: string) => {
  try {
    return localStorage.getItem(storageKey(user)) ?? "";
  } catch {
    // Sans stockage, on ne sait pas ce qui a été vu : mieux vaut ne rien annoncer à chaque page.
    return null;
  }
};

/** Annonce les badges gagnés, jusqu'à la visite de la page Progrès. */
export function NewBadges({ user, badges }: { user: string; badges: Badge[] }) {
  const seen = useSyncExternalStore(subscribe, () => read(user), () => null);
  if (seen === null) return null;
  const known = seen.split(",");
  const fresh = badges.filter(({ isEarned, code }) => isEarned && !known.includes(code));
  if (fresh.length === 0) return null;
  return (
    <section
      aria-labelledby="new-badges"
      className="relative mb-6 flex flex-wrap items-center gap-x-5 gap-y-3 rounded-2xl border border-line bg-surface p-5"
    >
      <span className="relative">
        <BadgeIcon badge={fresh[0]} />
        <Petals kind="burst" />
      </span>
      <div className="min-w-0 flex-1 basis-52">
        <h2 id="new-badges" className="text-lg font-semibold">
          {fresh.length > 1 ? `${fresh.length} nouveaux badges !` : "Nouveau badge !"}
        </h2>
        <p>{fresh.map(({ title }) => title).join(", ")}</p>
      </div>
      <Link
        href="/progress"
        className="inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4 hover:text-primary-hover"
      >
        Voir mes badges
      </Link>
    </section>
  );
}

/** À placer sur la page des badges : ce qui y est affiché n'est plus annoncé. */
export function MarkBadgesSeen({ user, codes }: { user: string; codes: string }) {
  useEffect(() => {
    try {
      localStorage.setItem(storageKey(user), codes);
    } catch {
      // Sans stockage, rien n'est annoncé.
    }
  }, [user, codes]);
  return null;
}
