import type { Metadata } from "next";
import { getLesson, getSeries } from "@/modules/grammar/queries";
import { PracticeRunner } from "@/modules/grammar/practice";

export async function generateMetadata({ params }: PageProps<"/grammar/[slug]/practice">): Promise<Metadata> {
  return { title: `Exercices : ${(await getLesson((await params).slug)).title_fr}` };
}

export default async function PracticePage({ params }: PageProps<"/grammar/[slug]/practice">) {
  const { slug } = await params;
  const [lesson, exercises] = await Promise.all([getLesson(slug), getSeries(slug)]);
  return (
    <div className="mx-auto max-w-2xl">
      <PracticeRunner slug={slug} title={lesson.title_fr} exercises={exercises} />
    </div>
  );
}
