"use client";

import { useEffect, useEffectEvent, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/cn";
import { Countdown } from "@/modules/play/countdown";
import { Petals } from "@/modules/play/petals";
import { GameResult } from "@/modules/play/result";
import { SoundToggle } from "@/modules/play/sound-toggle";
import { playCue } from "@/modules/play/sounds";
import { useCountdown } from "@/modules/play/use-countdown";
import { CHALLENGE_SECONDS, rightChoice, type Question } from "./domain";
import { saveScore, useScores } from "./scores";

type Result = { question: Question; isRight: boolean };
type RunnerProps = { user: string; today: string; questions: Question[] };

export function ChallengeRunner({ user, today, questions }: RunnerProps) {
  const scores = useScores(user);
  const [phase, setPhase] = useState<"ready" | "running" | "done">("ready");
  const [results, setResults] = useState<Result[]>([]);
  const [isRecord, setIsRecord] = useState(false);

  const finish = (all: Result[]) => {
    setResults(all);
    setIsRecord(saveScore(user, today, all.filter(({ isRight }) => isRight).length));
    setPhase("done");
    playCue("finish");
  };

  if (phase === "running") return <Game questions={questions} onFinish={finish} />;
  if (phase === "done") {
    const score = results.filter(({ isRight }) => isRight).length;
    return (
      <GameResult
        title={score === 0 ? "Temps écoulé" : `${score} ${score > 1 ? "bonnes réponses" : "bonne réponse"} !`}
        description={
          isRecord
            ? "Tu bats ton record."
            : results.length === 0
              ? "Tu n'as pas encore répondu. Réessaie quand tu veux."
              : `Sur ${results.length} ${results.length > 1 ? "questions" : "question"}, en 2 minutes.`
        }
        right={score}
        total={results.length}
        missed={results.filter(({ isRight }) => !isRight).map(({ question }) => question)}
        onReplay={() => setPhase("running")}
        back={{ href: "/dashboard", label: "Retour à l'accueil" }}
      />
    );
  }
  return (
    <div className="mx-auto max-w-2xl space-y-6">
      <h1 className="text-4xl font-bold tracking-tight">Défi du jour</h1>
      <p className="text-xl">
        Tu as 2 minutes. Trouve le plus de traductions possible, dans les deux sens. Il n&apos;y a rien à
        écouter : tu peux jouer sans le son.
      </p>
      {scores && (
        <p className="text-muted">
          {scores.day === today && `Ton score aujourd'hui : ${scores.best}. `}
          Ton record : {scores.record}.
        </p>
      )}
      <div className="flex items-center gap-3">
        <Button onClick={() => setPhase("running")} className="min-h-14 px-8 text-lg">
          C&apos;est parti
        </Button>
        <SoundToggle isLabelled />
      </div>
      <p className="max-w-prose text-muted">
        Le défi est un jeu : il ne change pas tes dates de révision. Tes scores sont gardés sur cet appareil.
      </p>
    </div>
  );
}

function Game({ questions, onFinish }: { questions: Question[]; onFinish: (results: Result[]) => void }) {
  const [index, setIndex] = useState(0);
  const [picked, setPicked] = useState<string | null>(null);
  const [results, setResults] = useState<Result[]>([]);
  const left = useCountdown(CHALLENGE_SECONDS, () => onFinish(results));
  const heading = useRef<HTMLHeadingElement>(null);
  const question = questions[index];
  const right = rightChoice(question);
  const score = results.filter(({ isRight }) => isRight).length;
  const streak = results.length - 1 - results.findLastIndex(({ isRight }) => !isRight);

  const advance = useEffectEvent(() => {
    if (index + 1 >= questions.length) {
      onFinish(results);
      return;
    }
    setIndex(index + 1);
    setPicked(null);
  });
  useEffect(() => {
    if (picked === null) return;
    // Après une erreur, on laisse le temps de lire la bonne réponse.
    const timer = setTimeout(advance, picked === right ? 450 : 1600);
    return () => clearTimeout(timer);
  }, [picked, right]);

  useEffect(() => heading.current?.focus({ preventScroll: true }), [index]);

  const choose = (choice: string) => {
    if (picked !== null) return;
    const isRight = choice === right;
    setPicked(choice);
    setResults([...results, { question, isRight }]);
    playCue(isRight ? "right" : "wrong", streak + 1);
  };

  return (
    <div className="mx-auto max-w-2xl">
      <Countdown left={left} duration={CHALLENGE_SECONDS} score={score} />
      <p className="mt-3 min-h-7 font-semibold text-primary">{streak >= 3 && `${streak} d'affilée !`}</p>
      <h1
        ref={heading}
        tabIndex={-1}
        lang={question.from}
        className="flex min-h-28 items-center font-display text-4xl font-bold wrap-break-word outline-none"
      >
        {question.from === "en" ? question.lemma : question.translation}
      </h1>
      <div className="mt-4 grid gap-3 sm:grid-cols-2">
        {question.choices.map((choice) => (
          <button
            key={`${index}-${choice}`}
            type="button"
            lang={question.from === "en" ? "fr" : "en"}
            aria-disabled={picked !== null}
            onClick={() => choose(choice)}
            className={cn(
              "relative min-h-16 rounded-xl border px-4 py-3 text-left text-lg wrap-break-word transition-colors",
              picked === null && "border-line-strong bg-surface hover:bg-sunken",
              picked !== null && choice === right && "pop border-primary bg-primary font-semibold text-on-primary",
              picked === choice && choice !== right && "border-danger bg-danger-soft text-danger",
              picked !== null && choice !== right && picked !== choice && "border-line bg-surface text-muted",
            )}
          >
            {choice}
            {picked === choice && choice === right && <Petals kind="burst" />}
          </button>
        ))}
      </div>
      <p role="status" className="sr-only">
        {picked !== null && (picked === right ? "Juste." : `Non, c'était : ${right}.`)}
      </p>
    </div>
  );
}
