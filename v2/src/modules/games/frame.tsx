import type { ReactNode } from "react";
import { BackLink } from "@/components/ui/back-link";
import { SoundToggle } from "@/modules/play/sound-toggle";

/** Avancement d'une leçon d'exercices. */
export function LessonFrame({ done, total, exit, children }: { done: number; total: number; exit: string; children: ReactNode }) {
  return (
    <div className="mx-auto max-w-2xl">
      <div className="flex items-center justify-between gap-4">
        <BackLink href={exit}>Quitter</BackLink>
        <SoundToggle />
      </div>
      <progress
        aria-label="Avancement de la leçon"
        max={total}
        value={done}
        className="mb-8 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
      />
      {children}
    </div>
  );
}
