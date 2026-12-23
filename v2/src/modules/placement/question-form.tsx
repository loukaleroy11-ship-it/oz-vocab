"use client";

import { useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { answerQuestion } from "./actions";
import { skillLabel } from "./domain";
import type { PlacementQuestion } from "./queries";

const optionClass =
  "flex min-h-13 cursor-pointer items-center rounded-xl border border-line-strong bg-surface px-4 py-3 transition-colors hover:bg-sunken has-checked:border-primary has-checked:bg-primary-soft has-checked:font-semibold has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary";

export function QuestionForm({ question }: { question: PlacementQuestion }) {
  const { state, pending, onSubmit } = useFormAction(answerQuestion);
  const heading = useRef<HTMLHeadingElement>(null);
  const { instruction, text, question: sentence, options } = question.prompt;

  // Question suivante : on remonte en haut et le lecteur d'écran l'annonce.
  useEffect(() => {
    if (question.answered === 0) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [question.answered]);

  return (
    <form method="post" onSubmit={onSubmit}>
      <input type="hidden" name="question" value={question.id} />
      <div className="flex justify-between gap-4 text-muted">
        <span>{skillLabel(question.skill)}</span>
        <span className="tabular-nums">
          Question {question.answered + 1} sur {question.total}
        </span>
      </div>
      <progress
        aria-label="Avancement du test"
        max={question.total}
        value={question.answered}
        className="mt-2 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
      />
      <h1 ref={heading} tabIndex={-1} className="mt-8 text-lg font-semibold outline-none">
        {instruction}
      </h1>
      {text && (
        <p lang="en" className="mt-4 rounded-2xl border border-line bg-surface p-5 leading-relaxed">
          {text}
        </p>
      )}
      <fieldset className="mt-4">
        <legend className="text-2xl leading-snug font-semibold">{sentence}</legend>
        <div className="mt-5 grid gap-2">
          {options.map((option, index) => (
            <label key={option} className={optionClass}>
              <input type="radio" name="choice" value={index} className="sr-only" />
              {option}
            </label>
          ))}
          <label className={`${optionClass} text-muted has-checked:text-ink`}>
            <input type="radio" name="choice" value="unknown" className="sr-only" />
            Je ne sais pas
          </label>
        </div>
      </fieldset>
      <div className="mt-6 space-y-4">
        {state.status === "error" && <Notice tone="error">{state.message}</Notice>}
        <Button type="submit" pending={pending} className="w-full sm:w-auto">
          Valider
        </Button>
      </div>
    </form>
  );
}
