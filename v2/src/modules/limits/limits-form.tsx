"use client";

import type { Limits } from "./domain";
import { useLimits } from "./use-limits";

const OPTIONS: Array<{ name: keyof Limits; label: string; hint: string }> = [
  {
    name: "cannotListen",
    label: "Je ne peux pas écouter",
    hint: "Les questions d'écoute se posent à l'écrit, et les exercices au micro sont remplacés.",
  },
  {
    name: "cannotSpeak",
    label: "Je ne peux pas parler",
    hint: "Les exercices au micro sont remplacés par des exercices écrits.",
  },
];

/** Enregistré dès qu'on coche : il n'y a pas de bouton à chercher. */
export function LimitsForm({ user }: { user: string }) {
  const { limits, change } = useLimits(user);
  return (
    <ul className="space-y-3">
      {OPTIONS.map(({ name, label, hint }) => (
        <li key={name}>
          <label className="flex min-h-12 cursor-pointer items-start gap-3 rounded-xl border border-line p-4 hover:bg-sunken">
            <input
              type="checkbox"
              checked={limits[name]}
              onChange={(event) => change({ [name]: event.target.checked })}
              aria-describedby={`${name}-hint`}
              className="mt-1 size-5 shrink-0 accent-primary"
            />
            <span>
              <span className="block font-semibold">{label}</span>
              <span id={`${name}-hint`} className="block text-base text-muted">
                {hint}
              </span>
            </span>
          </label>
        </li>
      ))}
    </ul>
  );
}
