"use client";

import { useEffect, useRef, useState, type Ref } from "react";
import { Button } from "@/components/ui/button";
import { ChoiceButton } from "@/components/ui/choice-button";
import { cn } from "@/lib/cn";
import { Petals } from "@/modules/play/petals";
import { playCue } from "@/modules/play/sounds";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import { findGap, type CardWord } from "@/modules/review/domain";
import { WordCard } from "@/modules/review/word-card";

type GuessWordProps = {
  title: string;
  word: CardWord;
  /** Traductions proposées, dont la bonne. */
  choices: string[];
  accent: Accent;
  headingRef?: Ref<HTMLHeadingElement>;
  onGuess?: (isRight: boolean) => void;
  onContinue: () => void;
};

/** On devine le sens d'un mot dans une phrase, puis sa fiche se dévoile. */
export function GuessWord({ title, word, choices, accent, headingRef, onGuess, onContinue }: GuessWordProps) {
  const [guess, setGuess] = useState<"right" | "wrong" | "unknown" | null>(null);
  const answer = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (guess === null) return;
    window.scrollTo(0, 0);
    answer.current?.focus({ preventScroll: true });
  }, [guess]);

  const choose = (choice: string | null) => {
    const result = choice === null ? "unknown" : choice === word.translation ? "right" : "wrong";
    setGuess(result);
    if (result === "right") playCue("right");
    onGuess?.(result === "right");
  };

  if (guess !== null) {
    return (
      <div className="space-y-6">
        <h1
          ref={answer}
          tabIndex={-1}
          className={cn("relative w-fit text-xl font-semibold outline-none", guess === "right" && "text-primary")}
        >
          {{ right: "Bien deviné !", wrong: "Pas tout à fait. Voici le mot.", unknown: "Voici le mot." }[guess]}
          {guess === "right" && <Petals kind="burst" />}
        </h1>
        <WordCard item={word} accent={accent} />
        <Button type="button" onClick={onContinue} className="w-full sm:w-auto">
          Continuer
        </Button>
      </div>
    );
  }

  const sentence = findGap(word);
  return (
    <div className="space-y-6">
      <h1 ref={headingRef} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
        {title}
      </h1>
      <div>
        <div className="flex flex-wrap items-center gap-2">
          <p lang="en" className="font-display text-4xl font-bold wrap-break-word">
            {word.lemma}
          </p>
          <ListenButton text={word.lemma} accent={accent} />
        </div>
        {sentence && (
          <p lang="en" className="mt-3 text-xl">
            {sentence.before}
            <mark className="rounded bg-accent px-1 font-semibold text-[#10231d]">{sentence.word}</mark>
            {sentence.after}
          </p>
        )}
      </div>
      <div className="grid gap-2 sm:grid-cols-2">
        {choices.map((choice) => (
          <ChoiceButton key={choice} onClick={() => choose(choice)}>
            {choice}
          </ChoiceButton>
        ))}
        <ChoiceButton onClick={() => choose(null)} className="text-muted sm:col-span-2">
          Aucune idée
        </ChoiceButton>
      </div>
    </div>
  );
}
