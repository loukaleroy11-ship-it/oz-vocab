import { BookOpenText, Clock, Compass, Flame, Sprout, Target } from "lucide-react";
import { cn } from "@/lib/cn";
import type { Badge } from "./domain";

const ICONS = { compass: Compass, sprout: Sprout, target: Target, flame: Flame, book: BookOpenText, clock: Clock };

export function BadgeIcon({ badge: { icon, isEarned } }: { badge: Badge }) {
  const Icon = ICONS[icon];
  return (
    <span
      aria-hidden
      className={cn(
        "grid size-14 shrink-0 place-items-center rounded-full",
        isEarned ? "bg-accent text-[#10231d]" : "border-2 border-dashed border-line-strong text-muted",
      )}
    >
      <Icon className="size-7" />
    </span>
  );
}

/** Avancement chiffré d'un badge à gagner. Un objectif unique se passe de compteur. */
export function BadgeProgress({ badge: { icon, title, done, target } }: { badge: Badge }) {
  if (target === 1) return null;
  return (
    <div className="mt-2 flex items-center gap-3">
      <progress
        aria-label={`Avancement : ${title}`}
        max={target}
        value={done}
        className="block h-2 w-full max-w-40 appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
      />
      <span className="text-sm whitespace-nowrap text-muted tabular-nums">
        {done} sur {target}
        {icon === "clock" && " min"}
      </span>
    </div>
  );
}

export function BadgeList({ badges }: { badges: Badge[] }) {
  return (
    <ul className="grid gap-x-6 gap-y-5 sm:grid-cols-2">
      {badges.map((badge) => (
        <li key={badge.code} className="flex items-start gap-4">
          <BadgeIcon badge={badge} />
          <div className="min-w-0 flex-1">
            <h3 className="text-lg font-semibold">{badge.title}</h3>
            <p className="text-muted">{badge.goal}</p>
            {!badge.isEarned && <BadgeProgress badge={badge} />}
          </div>
        </li>
      ))}
    </ul>
  );
}
