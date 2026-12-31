"use client";

import { useState, type Ref } from "react";
import { Button } from "@/components/ui/button";
import { ChoiceButton } from "@/components/ui/choice-button";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton, ListenPrompt } from "@/modules/vocabulary/listen";
import type { Sentence } from "./domain";
import { Verdict } from "./verdict";

type ListenSentenceProps = {
  sentence: Sentence;
  /** Traductions proposées, dont la bonne. */
  choices: string[];
  accent: Accent;
  headingRef: Ref<HTMLHeadingElement>;
  onAnswer: (isRight: boolean) => void;
  onCannotListen: () => void;
  onContinue: () => void;
};

/** Compréhension orale : la phrase ne s'écrit qu'après la réponse. */
export function ListenSentence({
  sentence,
  choices,
  accent,
  headingRef,
  onAnswer,
  onCannotListen,
  onContinue,
}: ListenSentenceProps) {
  const [isRight, setIsRight] = useState<boolean | null>(null);
  const answer = (given: boolean) => {
    setIsRight(given);
    onAnswer(given);
  };

  if (isRight !== null) {
    return (
      <div className="space-y-6">
        <Verdict isRight={isRight}>{isRight ? "Bien entendu !" : "Pas encore. Voici la phrase."}</Verdict>
        <div>
          <div className="flex flex-wrap items-center gap-2">
            <p lang="en" className="font-display text-3xl leading-snug font-bold">
              {sentence.en}
            </p>
            <ListenButton text={sentence.en} accent={accent} />
          </div>
          <p className="mt-2 text-lg text-muted">{sentence.fr}</p>
        </div>
        <Button onClick={onContinue} className="w-full sm:w-auto">
          Continuer
        </Button>
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <h1 ref={headingRef} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
        Écoute la phrase. Que veut-elle dire ?
      </h1>
      <ListenPrompt text={sentence.en} accent={accent} canSlowDown onCannotListen={onCannotListen} />
      <div className="grid gap-2">
        {choices.map((choice) => (
          <ChoiceButton key={choice} onClick={() => answer(choice === sentence.fr)}>
            {choice}
          </ChoiceButton>
        ))}
        <ChoiceButton onClick={() => answer(false)} className="text-muted">
          Je ne sais pas
        </ChoiceButton>
      </div>
    </div>
  );
}
