import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { NewBadges } from "@/modules/badges/new-badges";
import { getBadges } from "@/modules/badges/queries";
import { FinishParty } from "@/modules/play/finish";
import { MimosaBranch } from "@/modules/play/mimosa-branch";
import { getAccount } from "@/modules/profile/queries";
import { describeReviewDate, describeTime, needsFirstLesson } from "@/modules/review/domain";
import { getNextReview, getReviewOverview, getSummary } from "@/modules/review/queries";
import { StartReviewButton } from "@/modules/review/start-button";

export const metadata: Metadata = { title: "Bilan de la session" };

export default async function ReviewSummaryPage({ params }: PageProps<"/review/[id]">) {
  const { id } = await params;
  const [summary, overview, next, account, badges] = await Promise.all([
    getSummary(id),
    getReviewOverview(),
    getNextReview(),
    getAccount(),
    getBadges(),
  ]);
  if (!summary) redirect("/review");
  const canContinue = overview.due + overview.new + overview.open_remaining > 0;
  const figures = [
    { label: summary.reviewed > 1 ? "Mots révisés" : "Mot révisé", value: summary.reviewed },
    { label: "Bonnes réponses", value: `${summary.correct} sur ${summary.checked}` },
    { label: "Difficiles", value: summary.hard.length },
    { label: "À retravailler", value: summary.again.length },
    { label: "Temps", value: describeTime(summary.seconds) },
  ];
  return (
    <>
      <PageHeader title="Session terminée" description="Tes réponses ont fixé la prochaine date de chaque mot." />
      <FinishParty session={id} />
      <NewBadges user={account.id} badges={badges} />
      <div className="space-y-6">
        {summary.checked > 0 && (
          <div className="rounded-2xl bg-primary-soft p-5 sm:p-6">
            <p className="font-display text-2xl font-bold">{praise(summary.correct, summary.checked)}</p>
            <p className="mt-1">Une fleur ouverte par bonne réponse.</p>
            <MimosaBranch open={summary.correct} total={summary.checked} />
          </div>
        )}
        <dl className="grid grid-cols-2 gap-x-4 gap-y-6 rounded-2xl border border-line bg-surface p-5 sm:grid-cols-3 sm:p-6 lg:grid-cols-5">
          {figures.map(({ label, value }) => (
            <div key={label} className="flex flex-col-reverse justify-end">
              <dt className="text-base leading-snug text-muted">{label}</dt>
              <dd className="font-display text-3xl font-bold tabular-nums">{value}</dd>
            </div>
          ))}
        </dl>
        {summary.again.length > 0 && <WordPanel title="À retravailler" words={summary.again} />}
        {summary.hard.length > 0 && <WordPanel title="Difficiles" words={summary.hard} />}
        {summary.known.length > 0 && (
          <WordPanel
            title="Mots acquis"
            description="Ils ne reviendront plus. Ouvre un mot pour le réviser à nouveau."
            words={summary.known}
          />
        )}
        {next && !needsFirstLesson(overview, true) && (
          <Panel title="Place aux exercices" description="Entraîne-toi sur tes mots, autant de leçons que tu veux aujourd'hui.">
            <Link href="/review/lesson" className={buttonClass("primary", "min-h-14 px-8 text-lg")}>
              Faire les exercices
            </Link>
          </Panel>
        )}
        <Panel title="Prochaine session">
          <p className="mb-5">
            {canContinue
              ? "Il reste des mots à voir : tu peux continuer maintenant, ou revenir plus tard."
              : next
                ? `Reviens ${describeReviewDate(next, account.timezone)}.`
                : "Choisis de nouveaux mots pour continuer."}
          </p>
          <div className="flex flex-wrap items-start gap-3">
            {canContinue && <StartReviewButton label="Continuer" />}
            <Link href="/dashboard" className={buttonClass("secondary", canContinue ? "min-h-14" : undefined)}>
              Retour à l&apos;accueil
            </Link>
          </div>
        </Panel>
      </div>
    </>
  );
}

/** Le message suit le vrai résultat : on félicite une réussite, on encourage après une session difficile. */
function praise(correct: number, checked: number) {
  if (correct === checked) return "Sans faute, bravo !";
  if (correct / checked >= 0.7) return "Belle session !";
  if (correct > 0) return "Tu as tenu jusqu'au bout.";
  return "Tu as tenu jusqu'au bout. Ces mots vont revenir bientôt.";
}

type WordPanelProps = { title: string; description?: string; words: Array<{ id: string; lemma: string }> };

function WordPanel({ title, description, words }: WordPanelProps) {
  return (
    <Panel title={title} description={description}>
      <ul className="flex flex-wrap gap-2">
        {words.map((word) => (
          <li key={word.id}>
            <Link href={`/vocabulary/${word.id}`} lang="en" className={buttonClass("secondary", "px-4")}>
              {word.lemma}
            </Link>
          </li>
        ))}
      </ul>
    </Panel>
  );
}
