import type { Metadata } from "next";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { isMastered, SECTIONS, suggestLesson } from "@/modules/grammar/domain";
import { LessonList } from "@/modules/grammar/lesson-list";
import { getGrammarLevel, getLessons } from "@/modules/grammar/queries";

export const metadata: Metadata = { title: "Grammaire" };

export default async function GrammarPage() {
  const [lessons, level] = await Promise.all([getLessons(), getGrammarLevel()]);
  const next = suggestLesson(lessons, level);
  const mastered = lessons.filter(isMastered).length;
  return (
    <>
      <PageHeader
        title="Grammaire"
        description={`${mastered} ${mastered > 1 ? "leçons acquises" : "leçon acquise"} sur ${lessons.length}. Une leçon est acquise quand 80 % de ses exercices sont réussis.`}
      />
      <div className="space-y-10">
        {next && (
          <section aria-labelledby="next" className="rounded-2xl bg-primary-soft p-5 sm:p-6">
            <h2 id="next" className="text-muted">
              {next.attempted > 0 ? "À continuer" : level ? `Conseillée pour ton niveau ${level}` : "Pour commencer"}
            </h2>
            <p className="mt-1 mb-5 font-display text-2xl font-bold">{next.title_fr}</p>
            <Link href={`/grammar/${next.slug}`} className={buttonClass()}>
              Ouvrir la leçon
            </Link>
          </section>
        )}
        {SECTIONS.map(({ value, title, description }) => (
          <section key={value} aria-labelledby={value}>
            <h2 id={value} className="text-xl font-semibold">
              {title}
            </h2>
            <p className="mt-1 mb-4 text-muted">{description}</p>
            <LessonList lessons={lessons.filter(({ section }) => section === value)} />
          </section>
        ))}
        <p className="max-w-prose text-base text-muted">
          Leçons rédigées avec l&apos;aide d&apos;une IA, pas encore relues par un enseignant. Les niveaux sont indicatifs.
        </p>
      </div>
    </>
  );
}
