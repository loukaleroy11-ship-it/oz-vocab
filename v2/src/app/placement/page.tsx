import type { Metadata } from "next";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { QuestionForm } from "@/modules/placement/question-form";
import { getCurrentQuestion } from "@/modules/placement/queries";
import { StartButton } from "@/modules/placement/start-button";

export const metadata: Metadata = { title: "Test de niveau" };

export default async function PlacementPage() {
  const question = await getCurrentQuestion();
  if (question) return <QuestionForm key={question.id} question={question} />;
  return (
    <>
      <PageHeader
        title="Quel est ton niveau ?"
        description="19 questions de vocabulaire, de grammaire et de lecture. Compte environ 8 minutes."
      />
      <ul className="mb-8 max-w-prose list-disc space-y-2 pl-5">
        <li>Les questions deviennent plus faciles ou plus difficiles selon tes réponses.</li>
        <li>Si tu hésites trop, réponds « Je ne sais pas » : le résultat sera plus juste.</li>
        <li>Tu peux t&apos;arrêter et reprendre plus tard, tes réponses sont enregistrées.</li>
      </ul>
      <div className="flex flex-wrap items-start gap-3">
        <StartButton label="Commencer le test" />
        <Link href="/dashboard" className={buttonClass("secondary")}>
          Plus tard
        </Link>
      </div>
    </>
  );
}
