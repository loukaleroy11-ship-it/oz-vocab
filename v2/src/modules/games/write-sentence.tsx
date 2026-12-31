"use client";

import { useState, type FormEvent, type Ref } from "react";
import { Button } from "@/components/ui/button";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import type { GameWord, Sentence } from "./domain";
import { Verdict } from "./verdict";
import { compareWriting, type WrittenWord } from "./writing";

type WriteSentenceProps = {
  word: GameWord;
  sentence: Sentence;
  accent: Accent;
  headingRef: Ref<HTMLHeadingElement>;
  onAnswer: (isRight: boolean) => void;
  onContinue: () => void;
};

/** « same » : identique au modèle, donc juste. « other » : différent, la personne tranche. */
type Outcome = { kind: "same" | "unknown" } | { kind: "other"; words: WrittenWord[] };

/** Expression écrite : une phrase à traduire en anglais. */
export function WriteSentence({ word, sentence, accent, headingRef, onAnswer, onContinue }: WriteSentenceProps) {
  const [hasHint, setHasHint] = useState(false);
  const [outcome, setOutcome] = useState<Outcome | null>(null);

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const { isSame, words } = compareWriting(String(new FormData(event.currentTarget).get("answer")), sentence.en);
    setOutcome(isSame ? { kind: "same" } : { kind: "other", words });
    if (isSame) onAnswer(true);
  };
  const giveUp = () => {
    setOutcome({ kind: "unknown" });
    onAnswer(false);
  };
  const judge = (isRight: boolean) => {
    onAnswer(isRight);
    onContinue();
  };

  if (outcome !== null) {
    return (
      <div className="space-y-6">
        <Verdict isRight={outcome.kind === "same"}>
          {{ same: "C'est juste !", other: "Compare avec le modèle.", unknown: "Voici la phrase." }[outcome.kind]}
        </Verdict>
        {outcome.kind === "other" && (
          <div>
            <h2 className="font-semibold text-muted">Ta phrase</h2>
            <p lang="en" className="mt-1 text-2xl leading-snug wrap-break-word">
              {outcome.words.map(({ text, isExpected }, place) => (
                <span key={place}>
                  {isExpected ? text : <mark className="rounded bg-accent px-1 text-[#10231d]">{text}</mark>}{" "}
                </span>
              ))}
            </p>
          </div>
        )}
        <div>
          <h2 className="font-semibold text-muted">Le modèle</h2>
          <div className="mt-1 flex flex-wrap items-center gap-2">
            <p lang="en" className="font-display text-3xl leading-snug font-bold">
              {sentence.en}
            </p>
            <ListenButton text={sentence.en} accent={accent} />
          </div>
          <p className="mt-2 text-lg text-muted">{sentence.fr}</p>
        </div>
        {outcome.kind === "other" ? (
          <div className="space-y-3">
            <p>
              Les mots surlignés ne sont pas dans le modèle. Une autre façon de le dire peut être juste aussi : à toi de
              décider.
            </p>
            <div className="flex flex-wrap gap-3">
              <Button onClick={() => judge(false)}>À retravailler</Button>
              <Button variant="secondary" onClick={() => judge(true)}>
                Ma phrase est juste
              </Button>
            </div>
          </div>
        ) : (
          <Button onClick={onContinue} className="w-full sm:w-auto">
            Continuer
          </Button>
        )}
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <h1 ref={headingRef} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
        Écris cette phrase en anglais.
      </h1>
      <p className="font-display text-3xl leading-snug font-bold">{sentence.fr}</p>
      <form onSubmit={submit} className="space-y-4">
        <div>
          <label htmlFor="answer" className="mb-1.5 block font-semibold">
            Ta phrase
          </label>
          <textarea
            id="answer"
            name="answer"
            lang="en"
            required
            rows={2}
            maxLength={200}
            autoComplete="off"
            autoCorrect="off"
            spellCheck={false}
            className="w-full rounded-xl border border-line-strong bg-surface px-4 py-3 text-xl"
          />
          <p role="status" className="mt-1.5 min-h-6 text-base">
            {hasHint && (
              <>
                Le mot à employer : <span lang="en">{word.lemma}</span>
              </>
            )}
          </p>
        </div>
        <div className="flex flex-wrap gap-3">
          <Button type="submit">Vérifier</Button>
          {!hasHint && (
            <Button type="button" variant="secondary" onClick={() => setHasHint(true)}>
              Un indice
            </Button>
          )}
          <Button type="button" variant="secondary" onClick={giveUp}>
            Je ne sais pas
          </Button>
        </div>
      </form>
    </div>
  );
}
