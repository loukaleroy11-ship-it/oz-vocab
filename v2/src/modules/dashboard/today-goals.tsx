import Link from "next/link";
import type { goalProgress } from "./domain";

export function TodayGoals({ goals }: { goals: ReturnType<typeof goalProgress> }) {
  if (goals.length === 0) {
    return <p className="text-muted">Tu n&apos;as pas encore choisi d&apos;objectif.</p>;
  }
  return (
    <ul className="space-y-4">
      {goals.map(({ kind, label, unit, target, done }) => (
        <li key={kind}>
          <div className="flex justify-between gap-4">
            <span id={`goal-${kind}`}>{label}</span>
            <span className="text-muted tabular-nums">
              {done} / {target} {unit}
            </span>
          </div>
          <progress
            aria-labelledby={`goal-${kind}`}
            max={target}
            value={Math.min(done, target)}
            className="mt-1.5 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
          />
        </li>
      ))}
    </ul>
  );
}

export function EditGoalsLink() {
  return (
    <Link
      href="/profile"
      className="mt-5 inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4 hover:text-primary-hover"
    >
      Modifier mes objectifs
    </Link>
  );
}
