import { Check } from "lucide-react";
import { PageHeader } from "@/components/ui/page-header";
import { UPCOMING_SECTIONS, type UpcomingSection } from "./sections";

/** Annonce une section à venir, sans aucun bouton ni donnée fictive. */
export function UpcomingPage({ section }: { section: UpcomingSection }) {
  const { title, phase, summary, features } = UPCOMING_SECTIONS[section];
  return (
    <>
      <PageHeader title={title} description={summary} />
      <section className="max-w-xl rounded-2xl border border-dashed border-line-strong p-6">
        <h2 className="text-lg font-semibold">Pas encore disponible</h2>
        <p className="mt-1 text-muted">
          Cette partie est prévue à l&apos;étape {phase} de la construction. Elle contiendra :
        </p>
        <ul className="mt-4 space-y-2">
          {features.map((feature) => (
            <li key={feature} className="flex gap-3">
              <Check aria-hidden className="mt-1 size-4 shrink-0 text-primary" />
              {feature}
            </li>
          ))}
        </ul>
      </section>
    </>
  );
}
