import type { Metadata } from "next";
import { Panel } from "@/components/ui/panel";
import { formatDuration, goalProgress, lastSevenDays, overallLevel } from "@/modules/dashboard/domain";
import { getDashboard } from "@/modules/dashboard/queries";
import { SkillScale } from "@/modules/dashboard/skill-scale";
import { EditGoalsLink, TodayGoals } from "@/modules/dashboard/today-goals";
import { WeekChart } from "@/modules/dashboard/week-chart";
import { getGoals } from "@/modules/goals/queries";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Accueil" };

export default async function DashboardPage() {
  const [account, targets, { stats, levels, activity }] = await Promise.all([
    getAccount(),
    getGoals(),
    getDashboard(),
  ]);
  const goals = goalProgress(targets, activity.find((entry) => entry.day === stats.today));
  const level = overallLevel(levels);
  const isNew = stats.total_sessions === 0;

  const words = [
    { label: "En cours", value: stats.words_learning },
    { label: "Acquis", value: stats.words_acquired },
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
            ? "Ton compte est prêt. Les premières leçons arrivent avec le module Vocabulaire : tout ce que tu feras s'affichera ici."
            : "Voici où tu en es."}
        </p>
      </header>
      <div className="grid gap-6 lg:grid-cols-2">
        <Panel title="Aujourd'hui">
          <TodayGoals goals={goals} />
          <EditGoalsLink />
        </Panel>
        <div className="grid content-start gap-6">
          <Panel title="Mes mots">
            <Figures items={words} />
          </Panel>
          <Panel title="Ma régularité">
            <Figures items={habits} />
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
