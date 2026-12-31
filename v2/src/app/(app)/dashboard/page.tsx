import type { Metadata } from "next";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { Panel } from "@/components/ui/panel";
import { BadgeIcon, BadgeProgress } from "@/modules/badges/badge-list";
import { nextBadge } from "@/modules/badges/domain";
import { NewBadges } from "@/modules/badges/new-badges";
import { getBadges } from "@/modules/badges/queries";
import { ChallengeCard } from "@/modules/challenge/challenge-card";
import { formatDuration, goalProgress, lastSevenDays, overallLevel } from "@/modules/dashboard/domain";
import { getDashboard } from "@/modules/dashboard/queries";
import { SkillScale } from "@/modules/dashboard/skill-scale";
import { EditGoalsLink, TodayGoals } from "@/modules/dashboard/today-goals";
import { WeekChart } from "@/modules/dashboard/week-chart";
import { getGoals } from "@/modules/goals/queries";
import { getAccount } from "@/modules/profile/queries";
import { getKnownWords } from "@/modules/vocabulary/queries";

export const metadata: Metadata = { title: "Accueil" };

export default async function DashboardPage() {
  const [account, targets, { stats, levels, activity }, badges, known] = await Promise.all([
    getAccount(),
    getGoals(),
    getDashboard(),
    getBadges(),
    getKnownWords(),
  ]);
  const goals = goalProgress(targets, activity.find((entry) => entry.day === stats.today));
  const level = overallLevel(levels);
  const acquired = stats.words_acquired + known.size;
  const isNew = stats.total_sessions === 0 && stats.words_learning + acquired === 0;
  const isTested = levels.vocabulary !== undefined;

  const next = nextBadge(badges);

  const words = [
    { label: "En cours", value: stats.words_learning },
    { label: "Acquis", value: acquired },
    { label: "À réviser", value: stats.words_due },
  ];
  const habits = [
    { label: "Jours d'affilée", value: stats.current_streak },
    { label: "Sessions", value: stats.total_sessions },
    { label: "Temps total", value: formatDuration(stats.total_study_seconds) },
  ];

  return (
    <>
      <header className="mb-8">
        <h1 className="text-3xl font-bold tracking-tight break-words sm:text-4xl">
          Bonjour {account.displayName}
        </h1>
        <p className="mt-2 max-w-prose text-muted">
          {isNew
            ? `Tout est prêt. Commence par ${isTested ? "quelques mots" : "le test de niveau ou par quelques mots"} : tout ce que tu feras s'affichera ici.`
            : "Voici où tu en es."}
        </p>
      </header>
      <NewBadges user={account.id} badges={badges} />
      <ChallengeCard user={account.id} today={stats.today} />
      <div className="grid gap-6 lg:grid-cols-2">
        <Panel title="Aujourd'hui">
          <TodayGoals goals={goals} />
          <EditGoalsLink />
        </Panel>
        <div className="grid content-start gap-6">
          <Panel title="Mes mots">
            <Figures items={words} />
            <div className="mt-5 flex flex-wrap items-center gap-x-5 gap-y-2">
              <Link href="/review" className={buttonClass(isNew ? "secondary" : "primary")}>
                Réviser
              </Link>
              <Link
                href="/vocabulary?liste=suivis"
                className="inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4 hover:text-primary-hover"
              >
                Voir ma liste
              </Link>
            </div>
          </Panel>
          <Panel title="Ma régularité">
            <Figures items={habits} />
          </Panel>
          <Panel title={`Mes badges : ${badges.filter(({ isEarned }) => isEarned).length} sur ${badges.length}`}>
            {next && (
              <div className="mb-3 flex items-start gap-4">
                <BadgeIcon badge={next} />
                <div className="min-w-0 flex-1">
                  <p className="font-semibold">Bientôt : {next.title}</p>
                  <p className="text-muted">{next.goal}</p>
                  <BadgeProgress badge={next} />
                </div>
              </div>
            )}
            <Link
              href="/progress"
              className="inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4 hover:text-primary-hover"
            >
              Voir tous les badges
            </Link>
          </Panel>
        </div>
        <Panel
          title={level ? `Mon niveau : ${level}` : "Mon niveau"}
          description={
            level
              ? "Estimation interne, sans valeur de certification."
              : "Chaque compétence sera évaluée séparément, à partir de tes résultats."
          }
          className="lg:col-span-2"
        >
          <SkillScale levels={levels} />
          <Link
            href={isTested ? "/placement/result" : "/placement"}
            className={buttonClass(isTested ? "secondary" : "primary", "mt-6")}
          >
            {isTested ? "Voir mon résultat" : "Passer le test de niveau"}
          </Link>
        </Panel>
        <Panel title="Temps d'apprentissage" className="lg:col-span-2">
          <WeekChart days={lastSevenDays(stats.today, activity)} />
        </Panel>
      </div>
    </>
  );
}

function Figures({ items }: { items: Array<{ label: string; value: number | string }> }) {
  return (
    <dl className="grid grid-cols-3 gap-4">
      {items.map(({ label, value }) => (
        <div key={label} className="flex flex-col-reverse justify-end">
          <dt className="text-base leading-snug text-muted">{label}</dt>
          <dd className="font-display text-3xl font-bold tabular-nums">{value}</dd>
        </div>
      ))}
    </dl>
  );
}
