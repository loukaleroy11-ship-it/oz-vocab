import type { Metadata } from "next";
import Link from "next/link";
import { BackLink } from "@/components/ui/back-link";
import { buttonClass } from "@/components/ui/button";
import { LessonSheet, VerbTable } from "@/modules/grammar/lesson-sheet";
import { getIrregularVerbs, getLesson, getLessons } from "@/modules/grammar/queries";
import { getAccount } from "@/modules/profile/queries";

export async function generateMetadata({ params }: PageProps<"/grammar/[slug]">): Promise<Metadata> {
  return { title: (await getLesson((await params).slug)).title_fr };
}

export default async function LessonPage({ params }: PageProps<"/grammar/[slug]">) {
  const { slug } = await params;
  const [lesson, lessons, account] = await Promise.all([getLesson(slug), getLessons(), getAccount()]);
  const progress = lessons.find((item) => item.slug === slug);
  const verbs = slug === "irregular-verbs" ? await getIrregularVerbs() : null;
  const practice = (
    <Link href={`/grammar/${slug}/practice`} className={buttonClass()}>
      Faire les exercices
    </Link>
  );
  return (
    <>
      <BackLink href="/grammar">Grammaire</BackLink>
      <header className="mb-6">
        <h1 className="text-3xl font-bold tracking-tight sm:text-4xl">{lesson.title_fr}</h1>
        <p className="mt-2 text-muted">
          <span lang="en">{lesson.title_en}</span> · Niveau {lesson.cefr_level}
        </p>
      </header>
      <div className="space-y-6">
        <LessonSheet lesson={lesson} accent={account.accent} />
        {verbs && practice}
        {verbs && <VerbTable verbs={verbs} accent={account.accent} />}
        <section aria-label="Exercices" className="space-y-3">
          {progress && progress.attempted > 0 && (
            <p>
              {progress.correct} {progress.correct > 1 ? "exercices réussis" : "exercice réussi"} sur {progress.exercises}.
            </p>
          )}
          {practice}
        </section>
      </div>
    </>
  );
}
