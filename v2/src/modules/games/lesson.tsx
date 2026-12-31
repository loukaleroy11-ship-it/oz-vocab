"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { GameResult, type MissedWord } from "@/modules/play/result";
import { playCue } from "@/modules/play/sounds";
import { useLimits } from "@/modules/limits/use-limits";
import type { Accent } from "@/modules/vocabulary/domain";
import { playableStep, type LessonStep } from "./domain";
import { LessonFrame } from "./frame";
import { GapSentence } from "./gap-sentence";
import { GuessWord } from "./guess-word";
import { ListenSentence } from "./listen-sentence";
import { PairsBoard } from "./pairs-board";
import { SpeakSentence } from "./speak-sentence";
import { giveUpMicrophone, useMicrophone } from "./use-recorder";
import { WriteSentence } from "./write-sentence";

const BACK = { href: "/review", label: "Retour à Réviser" };

/** Une leçon d'exercices : elle fait travailler les mots appris sans changer leurs dates. */
export function Lesson({ steps, accent, user }: { steps: LessonStep[]; accent: Accent; user: string }) {
  const router = useRouter();
  const [index, setIndex] = useState(0);
  const [right, setRight] = useState(0);
  const [streak, setStreak] = useState(0);
  const [missed, setMissed] = useState<MissedWord[]>([]);
  const { limits, change } = useLimits(user);
  const hasMicrophone = useMicrophone();
  const step =
    index < steps.length
      ? playableStep(steps[index], {
          canListen: !limits.cannotListen,
          canSpeak: !limits.cannotSpeak && hasMicrophone,
        })
      : null;
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (index === 0) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [index, step?.kind]);

  if (step === null) {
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
  const answer = (isRight: boolean, word: MissedWord) => {
    playCue(isRight ? "right" : "wrong", streak + 1);
    count(isRight, [word]);
  };
  // Un réglage changé en route remplace l'exercice : la clé suit son genre.
  const key = `${index}-${step.kind}`;
  return (
    <LessonFrame done={index} total={steps.length} exit={BACK.href}>
      {step.kind === "guess" ? (
        <GuessWord
          key={key}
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
          key={key}
          round={step}
          accent={accent}
          isFirst={index === 0}
          onAnswer={(isRight) => answer(isRight, step.word)}
          onContinue={advance}
        />
      ) : step.kind === "listen" ? (
        <ListenSentence
          key={key}
          sentence={step.sentence}
          choices={step.choices}
          accent={accent}
          headingRef={heading}
          onAnswer={(isRight) => answer(isRight, step.word)}
          onCannotListen={() => change({ cannotListen: true })}
          onContinue={advance}
        />
      ) : step.kind === "speak" ? (
        <SpeakSentence
          key={key}
          sentence={step.sentence}
          accent={accent}
          headingRef={heading}
          onAnswer={(isRight) => {
            answer(isRight, step.word);
            advance();
          }}
          onCannotSpeak={() => change({ cannotSpeak: true })}
          onNoMicrophone={giveUpMicrophone}
        />
      ) : step.kind === "write" ? (
        <WriteSentence
          key={key}
          word={step.word}
          sentence={step.sentence}
          accent={accent}
          headingRef={heading}
          onAnswer={(isRight) => answer(isRight, step.word)}
          onContinue={advance}
        />
      ) : (
        <PairsBoard
          key={key}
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
