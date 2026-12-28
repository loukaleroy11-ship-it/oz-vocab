import { cn } from "@/lib/cn";
import { SoundToggle } from "./sound-toggle";

export const formatClock = (seconds: number) =>
  `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

/** Chrono, score et barre de temps d'un jeu contre la montre. */
export function Countdown({ left, duration, score }: { left: number; duration: number; score: number }) {
  return (
    <>
      <div className="flex items-center justify-between gap-4">
        <p role="timer" className={cn("font-display text-4xl font-bold tabular-nums", left <= 10 && "text-danger")}>
          {formatClock(left)}
        </p>
        <div className="flex items-center gap-2">
          <p className="text-lg font-semibold tabular-nums">Score : {score}</p>
          <SoundToggle />
        </div>
      </div>
      <progress
        aria-label="Temps restant"
        max={duration}
        value={left}
        className="mt-2 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-accent [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-accent"
      />
    </>
  );
}
