"use client";

import Link from "next/link";
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { cn } from "@/lib/cn";
import { answerExercise } from "./actions";
import { capitalize, type Correction, type GrammarExercise } from "./domain";

type PracticeProps = { slug: string; title: string; exercises: GrammarExercise[] };

export function PracticeRunner({ slug, title, exercises: initial }: PracticeProps) {
  // La série reste la même si la page est rafraîchie en arrière-plan pendant l'exercice.
  const [exercises] = useState(initial);
  const [index, setIndex] = useState(0);
  const [given, setGiven] = useState("");
  const [correction, setCorrection] = useState<Correction | null>(null);
  const [score, setScore] = useState(0);
  const [isSending, setIsSending] = useState(false);
  const [hasFailed, setHasFailed] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const series = useRef("");
  const operation = useRef("");
  const clock = useRef(0);

  useEffect(() => {
    series.current ||= crypto.randomUUID();
    operation.current = crypto.randomUUID();
    clock.current = Date.now();
  }, [index]);

  // Nouvel écran : on remonte en haut et le lecteur d'écran l'annonce.
  useEffect(() => {
    if (index === 0 && correction === null) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [index, correction]);

  if (index >= exercises.length) {
    const isPerfect = score === exercises.length;
    return (
      <div className="space-y-6">
        <h1 ref={heading} tabIndex={-1} className="text-3xl font-bold tracking-tight outline-none sm:text-4xl">
          {score} sur {exercises.length}
        </h1>
        <p className="max-w-prose text-lg">
          {isPerfect
            ? "Toutes tes réponses sont justes."
            : "Relis la leçon si besoin. Les exercices manqués reviendront en premier dans la prochaine série."}
        </p>
        <div className="flex flex-wrap gap-3">
          <Link href="/grammar" className={buttonClass(isPerfect ? "primary" : "secondary")}>
            Toutes les leçons
          </Link>
          <Button type="button" variant={isPerfect ? "secondary" : "primary"} onClick={() => window.location.reload()}>
            Nouvelle série
          </Button>
          <Link href={`/grammar/${slug}`} className={buttonClass("secondary")}>
            Relire la leçon
          </Link>
        </div>
      </div>
    );
  }

  const exercise = exercises[index];
  const send = async (answer: string) => {
    setIsSending(true);
    setHasFailed(false);
    const result = await answerExercise({
      exercise: exercise.id,
      answer,
      series: series.current,
      response_ms: Date.now() - clock.current,
      operation: operation.current,
    }).catch(() => null);
    setIsSending(false);
    if (!result) {
      setHasFailed(true);
      return;
    }
    setGiven(answer);
    setCorrection(result);
    if (result.correct) setScore(score + 1);
  };

  return (
    <div>
      <div className="flex items-center justify-between gap-4 text-muted">
        <span className="tabular-nums">
          Exercice {index + 1} sur {exercises.length}
        </span>
        <Link href={`/grammar/${slug}`} className="inline-flex min-h-11 items-center underline underline-offset-4 hover:text-ink">
          {title}
        </Link>
      </div>
      <progress
        aria-label="Avancement de la série"
        max={exercises.length}
        value={index + (correction ? 1 : 0)}
        className="mt-1 mb-8 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
      />
      {correction ? (
        <div className="space-y-6">
          <h1
            ref={heading}
            tabIndex={-1}
            className={cn("text-xl font-semibold outline-none", correction.correct ? "text-primary" : "text-danger")}
          >
            {correction.correct ? "C'est juste." : "Pas encore. Voici la réponse."}
          </h1>
          <div className="space-y-4 rounded-2xl border border-line bg-surface p-5 sm:p-6">
            <div>
              <Solution exercise={exercise} expected={correction.expected} />
              {exercise.translation && <p className="mt-1 text-lg text-muted">{exercise.translation}</p>}
            </div>
            {!correction.correct && given && (
              <p className="text-muted">
                Ta réponse : <span lang="en">{given}</span>
              </p>
            )}
            <p className="max-w-prose">{correction.explanation}</p>
          </div>
          <Button
            type="button"
            className="w-full sm:w-auto"
            onClick={() => {
              setCorrection(null);
              setIndex(index + 1);
            }}
          >
            {index + 1 < exercises.length ? "Continuer" : "Voir le résultat"}
          </Button>
        </div>
      ) : (
        <div className="space-y-6">
          <h1 ref={heading} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
            {exercise.prompt.instruction}
          </h1>
          {exercise.prompt.question && (
            <p className="text-2xl leading-snug font-semibold">
              <Gapped text={exercise.prompt.question} />
            </p>
          )}
          {exercise.translation && <p className="text-2xl leading-snug font-semibold">{exercise.translation}</p>}
          <AnswerForm key={exercise.id} exercise={exercise} isSending={isSending} onSend={send} />
          {hasFailed && <Notice tone="error">Ta réponse n&apos;est pas partie. Vérifie ta connexion et réessaie.</Notice>}
        </div>
      )}
    </div>
  );
}

/** Rend le trou lisible par un lecteur d'écran. */
function Gapped({ text, answer }: { text: string; answer?: string }) {
  const [before, after] = text.split("___");
  if (after === undefined) return text;
  return (
    <span lang="en">
      {before}
      {answer ? (
        <span className="text-primary">{answer}</span>
      ) : (
        <>
          <span aria-hidden>_____</span>
          <span className="sr-only">(à compléter)</span>
        </>
      )}
      {after}
    </span>
  );
}

function Solution({ exercise, expected }: { exercise: GrammarExercise; expected: string }) {
  const { question } = exercise.prompt;
  if (question?.includes("___") && expected !== "(rien)") {
    // Le verbe donné entre parenthèses ne sert plus une fois la phrase complétée.
    const sentence = question.replace(/___ \([^)]*\)/, "___");
    return (
      <p className="text-2xl leading-snug font-semibold">
        <Gapped text={sentence} answer={expected} />
      </p>
    );
  }
  const sentence = expected === "(rien)" && question ? question.replace("___ ", "") : expected;
  return (
    <p lang="en" className="text-2xl leading-snug font-semibold">
      {capitalize(sentence)}
    </p>
  );
}

type AnswerFormProps = { exercise: GrammarExercise; isSending: boolean; onSend: (answer: string) => void };

const chip =
  "min-h-12 rounded-xl border border-line-strong bg-surface px-4 text-lg transition-colors hover:bg-sunken disabled:opacity-60";

function AnswerForm({ exercise, isSending, onSend }: AnswerFormProps) {
  const skip = (
    <Button type="button" variant="secondary" disabled={isSending} onClick={() => onSend("")}>
      Je ne sais pas
    </Button>
  );
  if (exercise.type === "order") return <OrderForm exercise={exercise} isSending={isSending} onSend={onSend} skip={skip} />;
  if (exercise.type === "choice") {
    return (
      <div className="grid gap-2">
        {exercise.prompt.options.map((option) => (
          <button
            key={option}
            type="button"
            lang={option === "(rien)" ? undefined : "en"}
            disabled={isSending}
            onClick={() => onSend(option)}
            className={cn(chip, "min-h-14 py-3 text-left")}
          >
            {option}
          </button>
        ))}
        <button type="button" disabled={isSending} onClick={() => onSend("")} className={cn(chip, "min-h-14 py-3 text-left text-muted")}>
          Je ne sais pas
        </button>
      </div>
    );
  }
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    onSend(String(new FormData(event.currentTarget).get("answer")));
  };
  return (
    <form onSubmit={submit} className="space-y-4">
      <div>
        <label htmlFor="answer" className="mb-1.5 block font-semibold">
          Ta réponse
        </label>
        <input
          id="answer"
          name="answer"
          lang="en"
          required
          maxLength={120}
          autoComplete="off"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          className="min-h-14 w-full rounded-xl border border-line-strong bg-surface px-4 text-xl"
        />
      </div>
      <div className="flex flex-wrap gap-3">
        <Button type="submit" pending={isSending}>
          Vérifier
        </Button>
        {skip}
      </div>
    </form>
  );
}

/** On appuie sur les mots dans l'ordre ; un nouvel appui sur un mot placé le retire. */
function OrderForm({ exercise, isSending, onSend, skip }: AnswerFormProps & { skip: ReactNode }) {
  const { options, end } = exercise.prompt;
  const [placed, setPlaced] = useState<number[]>([]);
  return (
    <div className="space-y-6">
      <div role="group" aria-label="Ta phrase" className="flex min-h-18 flex-wrap items-center gap-2 border-b-2 border-line-strong pb-3">
        {placed.length === 0 && <span className="text-muted">Appuie sur les mots, dans l&apos;ordre.</span>}
        {placed.map((option) => (
          <button
            key={option}
            type="button"
            lang="en"
            aria-label={`Retirer ${options[option]}`}
            disabled={isSending}
            onClick={() => setPlaced(placed.filter((item) => item !== option))}
            className={cn(chip, "border-primary bg-primary-soft font-semibold")}
          >
            {options[option]}
          </button>
        ))}
        {placed.length === options.length && <span className="text-2xl font-semibold">{end}</span>}
      </div>
      <div role="group" aria-label="Mots à placer" className="flex min-h-12 flex-wrap gap-2">
        {options.map((word, option) =>
          placed.includes(option) ? null : (
            <button key={option} type="button" lang="en" disabled={isSending} onClick={() => setPlaced([...placed, option])} className={chip}>
              {word}
            </button>
          ),
        )}
      </div>
      <div className="flex flex-wrap gap-3">
        <Button
          type="button"
          pending={isSending}
          disabled={placed.length < options.length}
          onClick={() => onSend(placed.map((option) => options[option]).join(" "))}
        >
          Vérifier
        </Button>
        {skip}
      </div>
    </div>
  );
}
