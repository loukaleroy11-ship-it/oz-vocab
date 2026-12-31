import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { isUncertain, levelLabel, middleLevel, skillLabel, weakestSkill } from "@/modules/placement/domain";
import { getLatestResults } from "@/modules/placement/queries";
import { StartButton } from "@/modules/placement/start-button";
import { catalogHref, parseFilters } from "@/modules/vocabulary/domain";
import { getCatalog } from "@/modules/vocabulary/queries";

export const metadata: Metadata = { title: "Ton niveau" };

export default async function PlacementResultPage() {
  const results = await getLatestResults();
  if (!results?.length) redirect("/placement");

  const vocabulary = results.find(({ skill }) => skill === "vocabulary")!;
  const weakest = weakestSkill(results);
  const topics = results.filter(({ missedTopics }) => missedTopics.length > 0);
  const levelFilters = { ...parseFilters({}), level: vocabulary.level };
  const { total } = await getCatalog(levelFilters);

  return (
    <>
      <PageHeader
        title={`Ton niveau à l'écrit : ${levelLabel(middleLevel(results))}`}
        description="C'est une estimation interne pour adapter ton parcours, pas une certification."
      />
      <div className="space-y-6">
        <Panel title="Par compétence">
          <ul className="space-y-4">
            {results.map((result) => (
              <li key={result.skill} className="flex items-baseline justify-between gap-4">
                <span>
                  <span className="block">{skillLabel(result.skill)}</span>
                  <span className="block text-base text-muted">
                    {result.correct} {result.correct > 1 ? "bonnes réponses" : "bonne réponse"} sur {result.answered}
                    {isUncertain(result) && ", entre deux niveaux : à confirmer"}
                  </span>
                </span>
                <span className="font-display text-2xl font-bold whitespace-nowrap">{levelLabel(result.level)}</span>
              </li>
            ))}
          </ul>
          <p className="mt-5 text-muted">
            L&apos;écoute, l&apos;expression orale et l&apos;expression écrite ne sont pas encore évaluées.
          </p>
        </Panel>

        {topics.length > 0 && (
          <Panel title="À revoir" description="Des points de ton niveau, ou plus simples, que tu as manqués.">
            <ul className="space-y-2">
              {topics.map(({ skill, missedTopics }) => (
                <li key={skill}>
                  <span className="font-semibold">{skillLabel(skill)}</span> : {missedTopics.join(", ")}
                </li>
              ))}
            </ul>
          </Panel>
        )}

        <Panel title="Par où commencer">
          <p className="max-w-prose">
            {weakest
              ? `Ta priorité est la partie « ${skillLabel(weakest.skill)} », un peu en retrait par rapport au reste.`
              : "Tes trois compétences écrites sont au même niveau : avance sur toutes à la fois."}{" "}
            {total > 0
              ? `Pour le vocabulaire, commence par les mots de niveau ${vocabulary.level}.`
              : `Le catalogue n'a pas encore de mots de niveau ${vocabulary.level} : parcours les niveaux précédents pour repérer ceux qui te manquent.`}
          </p>
          <div className="mt-5 flex flex-wrap items-start gap-3">
            <Link href={total > 0 ? catalogHref(levelFilters) : "/vocabulary"} className={buttonClass()}>
              {total > 0 ? `Voir les mots ${vocabulary.level}` : "Voir le vocabulaire"}
            </Link>
            <Link href="/grammar" className={buttonClass("secondary")}>
              Voir la grammaire
            </Link>
            <StartButton label="Refaire le test" variant="secondary" />
          </div>
        </Panel>
      </div>
    </>
  );
}
