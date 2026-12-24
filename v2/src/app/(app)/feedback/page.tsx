import type { Metadata } from "next";
import { BackLink } from "@/components/ui/back-link";
import { PageHeader } from "@/components/ui/page-header";
import { describeDevice, FEEDBACK_KINDS } from "@/modules/feedback/domain";
import { getAllFeedback } from "@/modules/feedback/queries";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Avis reçus" };

const kindLabel = Object.fromEntries(FEEDBACK_KINDS.map(({ value, label }) => [value, label]));

export default async function FeedbackPage() {
  const [feedback, account] = await Promise.all([getAllFeedback(), getAccount()]);
  const formatDate = new Intl.DateTimeFormat("fr-FR", {
    dateStyle: "long",
    timeStyle: "short",
    timeZone: account.timezone,
  });
  return (
    <>
      <BackLink href="/profile">Profil</BackLink>
      <PageHeader
        title="Avis reçus"
        description={feedback.length ? "Les plus récents d'abord." : "Aucun avis pour l'instant."}
      />
      <ul className="space-y-4">
        {feedback.map((item) => (
          <li key={item.id} className="rounded-2xl border border-line bg-surface p-5">
            <p className="font-semibold">{kindLabel[item.kind]}</p>
            <p className="mt-2 break-words whitespace-pre-wrap">{item.message}</p>
            <p className="mt-3 text-base break-words text-muted">
              {item.author ?? "Sans prénom"}, le {formatDate.format(new Date(item.created_at))}
              <br />
              Page {item.page ?? "inconnue"} · {describeDevice(item.device)}
            </p>
          </li>
        ))}
      </ul>
    </>
  );
}
