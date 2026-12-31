import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { buildLesson } from "@/modules/games/domain";
import { Lesson } from "@/modules/games/lesson";
import { getGameWords, newSeed } from "@/modules/games/queries";
import { getAccount } from "@/modules/profile/queries";
import { needsFirstLesson } from "@/modules/review/domain";
import { getReviewOverview, hasFinishedToday } from "@/modules/review/queries";

export const metadata: Metadata = { title: "Leçon d'exercices" };

export default async function LessonPage() {
  const [words, account, seed, overview, isDone] = await Promise.all([
    getGameWords(),
    getAccount(),
    newSeed(),
    getReviewOverview(),
    hasFinishedToday(),
  ]);
  if (needsFirstLesson(overview, isDone)) redirect("/review");
  const steps = buildLesson(words, seed);
  if (steps.length === 0) redirect("/review");
  return <Lesson key={seed} steps={steps} accent={account.accent} user={account.id} />;
}
