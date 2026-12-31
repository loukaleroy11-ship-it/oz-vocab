const weekday = new Intl.DateTimeFormat("fr-FR", { weekday: "long", timeZone: "UTC" });

/** Nombre de mots attendus chaque jour. */
export function UpcomingReviews({ days }: { days: Array<{ day: string; count: number }> }) {
  const most = Math.max(...days.map(({ count }) => count));
  return (
    <ul className="space-y-2">
      {days.map(({ day, count }, index) => (
        <li key={day} className="grid grid-cols-[6.5rem_1fr_2.5rem] items-center gap-3">
          <span className="first-letter:uppercase">
            {index === 0 ? "aujourd'hui" : weekday.format(new Date(`${day}T00:00:00Z`))}
          </span>
          <span aria-hidden className="h-3 rounded-full bg-sunken">
            <span
              className="block h-full rounded-full bg-primary"
              style={{ width: count ? `max(0.75rem, ${(count / most) * 100}%)` : 0 }}
            />
          </span>
          <span className="text-right tabular-nums">
            {count}
            <span className="sr-only"> {count > 1 ? "mots" : "mot"}</span>
          </span>
        </li>
      ))}
    </ul>
  );
}
