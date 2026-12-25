const weekday = new Intl.DateTimeFormat("fr-FR", { weekday: "long", timeZone: "UTC" });

/** Temps d'apprentissage des sept derniers jours. */
export function WeekChart({ days }: { days: Array<{ day: string; minutes: number }> }) {
  const longest = Math.max(...days.map((day) => day.minutes));
  if (longest === 0) {
    return (
      <p className="text-muted">
        Rien d&apos;enregistré sur les sept derniers jours. Ton temps s&apos;affichera ici dès ta
        première activité.
      </p>
    );
  }
  return (
    <ul className="grid h-44 grid-cols-7 gap-2">
      {days.map(({ day, minutes }) => {
        const name = weekday.format(new Date(`${day}T00:00:00Z`));
        return (
          <li key={day} className="flex flex-col items-center justify-end gap-1 text-sm">
            <span className="sr-only">{`${name} : ${minutes} min`}</span>
            <span aria-hidden className="tabular-nums">{minutes || ""}</span>
            <span
              aria-hidden
              className="w-full max-w-8 rounded-t bg-primary"
              style={{ height: minutes ? `${Math.max(3, (minutes / longest) * 72)}%` : "2px" }}
            />
            <span aria-hidden className="text-muted">{name.slice(0, 3)}</span>
          </li>
        );
      })}
    </ul>
  );
}
