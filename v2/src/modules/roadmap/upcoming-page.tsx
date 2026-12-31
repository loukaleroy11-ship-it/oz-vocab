import { Check } from "lucide-react";
import { PageHeader } from "@/components/ui/page-header";
import { UPCOMING_SECTIONS, type UpcomingSection } from "./sections";

/** Annonce une section à venir, sans aucun bouton ni donnée fictive. */
export function UpcomingPage({ section }: { section: UpcomingSection }) {
  const { title, summary } = UPCOMING_SECTIONS[section];
  return (
    <>
      <PageHeader title={title} description={summary} />
      <UpcomingNotice section={section} />
    </>
  );
}

type UpcomingNoticeProps = { section: UpcomingSection; title?: string; subject?: string };

/** Ce qui manque encore à une section. */
export function UpcomingNotice({ section, title = "Pas encore disponible", subject = "Cette partie" }: UpcomingNoticeProps) {
  const { phase, features } = UPCOMING_SECTIONS[section];
  return (
      <section className="max-w-xl rounded-2xl border border-dashed border-line-strong p-6">
        <h2 className="text-lg font-semibold">{title}</h2>
        <p className="mt-1 text-muted">
          {subject} est prévue à l&apos;étape {phase} de la construction. Elle contiendra :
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
  );
}
