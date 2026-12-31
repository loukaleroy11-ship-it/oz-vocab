"use client";

import { Timer } from "lucide-react";
import Link from "next/link";
import { useScores } from "./scores";

/** Entrée du défi sur l'accueil. */
export function ChallengeCard({ user, today }: { user: string; today: string }) {
  const scores = useScores(user);
  const isPlayed = scores?.day === today;
  return (
    <section
      aria-labelledby="challenge-title"
      className="mb-6 flex flex-wrap items-center gap-x-6 gap-y-4 rounded-2xl bg-primary p-5 text-on-primary sm:p-6"
    >
      <Timer aria-hidden className="size-10 shrink-0 text-accent max-sm:hidden" />
      <div className="min-w-0 flex-1 basis-60">
        <h2 id="challenge-title" className="text-2xl font-bold">
          Défi du jour
        </h2>
        <p className="mt-1">
          {isPlayed
            ? `Ton score aujourd'hui : ${scores.best}. Ton record : ${scores.record}.`
            : "Trouve le plus de mots possible en 2 minutes."}
        </p>
      </div>
      <Link
        href="/challenge"
        className="inline-flex min-h-14 items-center justify-center rounded-xl bg-accent px-7 text-lg font-semibold text-[#10231d] transition-opacity hover:opacity-90 focus-visible:outline-current"
      >
        {isPlayed ? "Rejouer" : "Relever le défi"}
      </Link>
    </section>
  );
}
