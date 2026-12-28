"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import { Button } from "@/components/ui/button";
import { ChoiceButton } from "@/components/ui/choice-button";
import { cn } from "@/lib/cn";
import { Petals } from "@/modules/play/petals";
import { checkTyped } from "@/modules/review/domain";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import type { GapRound } from "./domain";

type GapSentenceProps = {
  round: GapRound;
  accent: Accent;
  isFirst: boolean;
  onAnswer: (isRight: boolean) => void;
  onContinue: () => void;
};

/** Une phrase à compléter, puis sa correction. */
export function GapSentence({ round: { word, gap, choices }, accent, isFirst, onAnswer, onContinue }: GapSentenceProps) {
  /** 0 : aucun indice. 1 : première lettre et longueur. 2 : quatre propositions. */
  const [hint, setHint] = useState(0);
  const [outcome, setOutcome] = useState<ReturnType<typeof checkTyped> | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (isFirst && outcome === null) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [isFirst, outcome]);

  const answer = (text: string) => {
    const result = checkTyped(word, text);
    setOutcome(result);
    onAnswer(result !== "wrong");
  };
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    answer(String(new FormData(event.currentTarget).get("answer")));
  };
  const letters = [...gap.word];

  return (
    <div className="space-y-6">
      <h1
        ref={heading}
        tabIndex={-1}
        className={cn("relative w-fit text-lg font-semibold text-muted outline-none", outcome && outcome !== "wrong" && "text-primary")}
      >
        {outcome === null
          ? "Complète la phrase."
          : { right: "C'est juste !", almost: "Presque : regarde l'orthographe.", wrong: "Pas encore. Voici la réponse." }[outcome]}
        {outcome !== null && outcome !== "wrong" && <Petals kind="burst" />}
      </h1>
      <div>
        <div className="flex flex-wrap items-center gap-2">
          <p lang="en" className="font-display text-3xl leading-snug font-bold">
            {gap.before}
            {outcome === null ? (
              <>
                <span aria-hidden>_____</span>
                <span className="sr-only">(mot manquant)</span>
              </>
            ) : (
              <mark className={cn("rounded px-1", outcome === "wrong" ? "bg-danger-soft text-danger" : "bg-accent text-[#10231d]")}>
                {gap.word}
              </mark>
            )}
            {gap.after}
          </p>
          {outcome !== null && <ListenButton text={gap.before + gap.word + gap.after} accent={accent} />}
        </div>
        <p className="mt-2 text-lg text-muted">{gap.translation}</p>
      </div>
      {outcome !== null ? (
        <Button onClick={onContinue} className="w-full sm:w-auto">
          Continuer
        </Button>
      ) : hint === 2 ? (
        <div className="grid gap-2 sm:grid-cols-2">
          {choices.map((choice) => (
            <ChoiceButton key={choice} lang="en" onClick={() => answer(choice)}>
              {choice}
            </ChoiceButton>
          ))}
        </div>
      ) : (
        <form onSubmit={submit} className="space-y-4">
          <div>
            <label htmlFor="answer" className="mb-1.5 block font-semibold">
              Le mot qui manque
            </label>
            <input
              id="answer"
              name="answer"
              lang="en"
              required
              maxLength={80}
              autoComplete="off"
              autoCapitalize="none"
              autoCorrect="off"
              spellCheck={false}
              className="min-h-14 w-full rounded-xl border border-line-strong bg-surface px-4 text-xl"
            />
            <p role="status" className="mt-1.5 min-h-6 text-base">
              {hint === 1 && (
                <>
                  {`Il commence par « ${letters[0]} »`}
                  {letters.length > 1 ? ` et compte ${letters.length} lettres.` : " et n'a qu'une lettre."}
                </>
              )}
            </p>
          </div>
          <div className="flex flex-wrap gap-3">
            <Button type="submit">Vérifier</Button>
            <Button type="button" variant="secondary" onClick={() => setHint(hint + 1)}>
              {hint === 0 ? "Un indice" : "Voir quatre choix"}
            </Button>
          </div>
        </form>
      )}
    </div>
  );
}
