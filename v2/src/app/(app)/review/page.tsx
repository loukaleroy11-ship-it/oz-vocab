import type { Metadata } from "next";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { getAccount } from "@/modules/profile/queries";
import { describeReviewDate, needsFirstLesson } from "@/modules/review/domain";
import { getNextReview, getReviewOverview, hasFinishedToday } from "@/modules/review/queries";
import { StartReviewButton } from "@/modules/review/start-button";
import { UpcomingReviews } from "@/modules/review/upcoming";

export const metadata: Metadata = { title: "Réviser" };

export default async function ReviewPage() {
  const [overview, next, account, isDone] = await Promise.all([
    getReviewOverview(),
    getNextReview(),
    getAccount(),
    hasFinishedToday(),
  ]);
  const inSession = Math.min(overview.due, overview.session_size) + overview.new;
  const waiting = [
    overview.due > 0 && `${plural(overview.due, "mot", "mots")} à revoir`,
    overview.new > 0 && plural(overview.new, "nouveau mot", "nouveaux mots"),
  ]
    .filter(Boolean)
    .join(" et ");
  const hasSchedule = overview.upcoming.some(({ count }) => count > 0);
  return (
    <>
      <PageHeader title="Réviser" description="Chaque mot revient juste avant que tu risques de l'oublier." />
      <div className="space-y-6">
        {overview.open_remaining > 0 ? (
          <section className="space-y-5">
            <p className="text-xl">
              Ta session est en cours : il reste {plural(overview.open_remaining, "mot", "mots")}.
            </p>
            <StartReviewButton label="Reprendre" />
          </section>
        ) : needsFirstLesson(overview, isDone) ? (
          <section className="space-y-5">
            <h2 className="text-2xl font-bold">Première leçon du jour</h2>
            <p className="text-xl">
              {waiting}
              {overview.due > overview.session_size && `, par sessions de ${overview.session_size}`}.
            </p>
            <p className="max-w-prose text-muted">
              Tu apprends d&apos;abord les mots du jour. Les exercices s&apos;ouvrent ensuite, autant de fois que tu veux.
            </p>
            <StartReviewButton label="Commencer la leçon" />
          </section>
        ) : next ? (
          <section className="space-y-5">
            <h2 className="text-2xl font-bold">Leçon d&apos;exercices</h2>
            <p className="max-w-prose text-xl">
              {isDone ? "Ta première leçon du jour est faite." : "Rien à réviser pour l'instant."} Entraîne-toi sur tes
              mots, autant de fois que tu veux.
            </p>
            <Link href="/review/lesson" className={buttonClass("primary", "min-h-14 px-8 text-lg")}>
              Nouvelle leçon
            </Link>
            <p className="max-w-prose text-muted">
              Ces exercices ne changent pas tes dates.
              {inSession === 0 && ` Prochaine révision ${describeReviewDate(next, account.timezone)}.`}
            </p>
            {inSession > 0 && (
              <div className="space-y-3">
                <p>Il reste aussi {waiting}.</p>
                <StartReviewButton label={overview.new > 0 ? "Apprendre d'autres mots" : "Continuer les révisions"} />
              </div>
            )}
          </section>
        ) : (
          <section className="space-y-5">
            <p className="text-xl">
              Rien à réviser pour l&apos;instant.{inSession > 0 && ` Tu peux découvrir ${waiting}.`}
            </p>
            {inSession > 0 && <StartReviewButton label="Apprendre d'autres mots" />}
            <Link href="/vocabulary" className={buttonClass("secondary")}>
              Choisir d&apos;autres mots
            </Link>
          </section>
        )}
        {hasSchedule && (
          <Panel title="Les sept prochains jours">
            <UpcomingReviews days={overview.upcoming} />
          </Panel>
        )}
        <Panel title="Comment ça marche">
          <ol className="max-w-prose list-decimal space-y-2 pl-5">
            <li>Tu apprends un mot, puis tu le revois le 3e, le 7e et le 21e jour.</li>
            <li>Ensuite il est acquis, et revient de plus en plus rarement selon tes réponses.</li>
            <li>Si tu l&apos;oublies, il revient dès le lendemain.</li>
          </ol>
        </Panel>
      </div>
    </>
  );
}

const plural = (count: number, one: string, many: string) => `${count} ${count > 1 ? many : one}`;
