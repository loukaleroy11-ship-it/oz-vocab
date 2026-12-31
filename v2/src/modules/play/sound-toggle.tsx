"use client";

import { Volume2, VolumeX } from "lucide-react";
import { cn } from "@/lib/cn";
import { useSounds } from "./sounds";

/** Coupe les sons de jeu, pas la prononciation des mots. */
export function SoundToggle({ isLabelled = false }: { isLabelled?: boolean }) {
  const { isOn, toggle } = useSounds();
  const Icon = isOn ? Volume2 : VolumeX;
  return (
    <button
      type="button"
      onClick={toggle}
      aria-pressed={isOn}
      aria-label="Sons de jeu"
      title={isOn ? "Couper les sons de jeu" : "Remettre les sons de jeu"}
      className={cn(
        "inline-flex min-h-11 min-w-11 shrink-0 items-center justify-center gap-2 rounded-xl text-muted hover:bg-sunken hover:text-ink",
        isLabelled && "px-3",
      )}
    >
      <Icon aria-hidden className="size-5" />
      {isLabelled && <span aria-hidden>Sons de jeu : {isOn ? "oui" : "non"}</span>}
    </button>
  );
}
