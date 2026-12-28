"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { GameResult, type MissedWord } from "@/modules/play/result";
import { playCue } from "@/modules/play/sounds";
import type { Accent } from "@/modules/vocabulary/domain";
import type { LessonStep } from "./domain";
import { LessonFrame } from "./frame";
import { GapSentence } from "./gap-sentence";
import { GuessWord } from "./guess-word";
import { PairsBoard } from "./pairs-board";

const BACK = { href: "/review", label: "Retour à Réviser" };

/** Une leçon d'exercices : elle fait travailler les mots appris sans changer leurs dates. */
export function Lesson({ steps, accent }: { steps: LessonStep[]; accent: Accent }) {
  const router = useRouter();
  const [index, setIndex] = useState(0);
  const [right, setRight] = useState(0);
  const [streak, setStreak] = useState(0);
  const [missed, setMissed] = useState<MissedWord[]>([]);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (index === 0) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [index]);

  if (index === steps.length) {
    return (
      <GameResult
        title="Leçon terminée !"
        description={`${right} ${right > 1 ? "exercices réussis" : "exercice réussi"} sur ${steps.length}. Tu peux enchaîner autant de leçons que tu veux.`}
        right={right}
        total={steps.length}
        missed={missed}
        replayLabel="Nouvelle leçon"
        // Le serveur prépare une autre leçon, et la page repart de zéro avec elle.
        onReplay={() => router.refresh()}
        back={BACK}
      />
    );
  }

  const count = (isRight: boolean, words: MissedWord[]) => {
    if (isRight) setRight(right + 1);
    else setMissed([...missed, ...words]);
    setStreak(isRight ? streak + 1 : 0);
  };
  const advance = () => {
    if (index + 1 === steps.length) playCue("finish");
    setIndex(index + 1);
  };
  const step = steps[index];
  return (
    <LessonFrame done={index} total={steps.length} exit={BACK.href}>
      {step.kind === "guess" ? (
        <GuessWord
          key={index}
          title="Que veut dire ce mot dans la phrase ?"
          word={step.word}
          choices={step.choices}
          accent={accent}
          headingRef={heading}
          onGuess={(isRight) => count(isRight, [step.word])}
          onContinue={advance}
        />
      ) : step.kind === "gap" ? (
        <GapSentence
          key={index}
          round={step}
          accent={accent}
          isFirst={index === 0}
          onAnswer={(isRight) => {
            playCue(isRight ? "right" : "wrong", streak + 1);
            count(isRight, [step.word]);
          }}
          onContinue={advance}
        />
      ) : (
        <PairsBoard
          key={index}
          board={step.board}
          headingRef={heading}
          onCleared={(wrong) => {
            count(wrong.length === 0, wrong);
            advance();
          }}
        />
      )}
    </LessonFrame>
  );
}
