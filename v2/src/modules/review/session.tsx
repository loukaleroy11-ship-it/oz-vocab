"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { cn } from "@/lib/cn";
import type { Accent } from "@/modules/vocabulary/domain";
import { submitReview } from "./actions";
import { buildSteps, describeInterval, RATINGS, retryStep, type Rating, type ReviewItem } from "./domain";
import { ExerciseView, type Answer, type Outcome } from "./exercise";
import type { ReviewSession } from "./queries";
import { WordCard } from "./word-card";

const VERDICTS: Record<Outcome, string> = {
  right: "C'est juste.",
  almost: "C'est juste, à une lettre près. Regarde l'orthographe.",
  wrong: "Pas encore. Voici la réponse.",
  open: "Compare avec la fiche. L'idée est-elle la même ?",
};

export function ReviewRunner({ session, accent }: { session: ReviewSession; accent: Accent }) {
  const router = useRouter();
  const [steps, setSteps] = useState(() => buildSteps(session.items));
  const [index, setIndex] = useState(0);
  const [answered, setAnswered] = useState(session.total - session.items.length);
  const [answer, setAnswer] = useState<Answer | null>(null);
  const outcome = answer?.outcome ?? null;
  const [saving, setSaving] = useState<Rating | null>(null);
  const [hasFailed, setHasFailed] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  // Temps écoulé depuis la dernière réponse enregistrée, découverte des mots comprise.
  const clock = useRef(0);
  // Un renvoi après une coupure garde le même identifiant, pour ne compter qu'une fois.
  const operation = useRef("");

  useEffect(() => {
    clock.current = Date.now();
  }, []);
  useEffect(() => {
    operation.current = crypto.randomUUID();
  }, [index]);

  // Nouvel écran : on remonte en haut et le lecteur d'écran l'annonce.
  useEffect(() => {
    if (index === 0 && outcome === null) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [index, outcome]);

  const step = steps[index];

  const advance = (all = steps) => {
    if (index + 1 >= all.length) {
      router.push(`/review/${session.id}`);
      return;
    }
    setIndex(index + 1);
    setAnswer(null);
  };

  const rate = async (rating: Rating) => {
    if (step.kind !== "exercise" || outcome === null) return;
    setSaving(rating);
    setHasFailed(false);
    const result = await submitReview({
      session: session.id,
      word: step.item.id,
      rating,
      exercise: step.exercise,
      correct: outcome === "open" ? null : outcome !== "wrong",
      response_ms: Date.now() - clock.current,
      operation: operation.current,
    }).catch(() => "failed" as const);
    setSaving(null);
    if (result === "failed") {
      setHasFailed(true);
      return;
    }
    clock.current = Date.now();
    setAnswered(answered + 1);
    const next = rating === "again" && result === "saved" ? [...steps, retryStep(step.item, step.exercise)] : steps;
    setSteps(next);
    advance(next);
  };

  const isRight = outcome === "right" || outcome === "almost";
  const next = step.kind === "exercise" && outcome !== null && (
    <div className="space-y-4">
      {step.isRetry ? (
        <Button type="button" onClick={() => advance()} className="w-full sm:w-auto">
          Continuer
        </Button>
      ) : (
        <RatingButtons item={step.item} outcome={outcome} saving={saving} onRate={rate} />
      )}
      {hasFailed && (
        <Notice tone="error">Ta réponse n&apos;a pas été enregistrée. Vérifie ta connexion et réessaie.</Notice>
      )}
    </div>
  );

  return (
    <div className="mx-auto max-w-2xl">
      <div className="flex items-center justify-between gap-4 text-muted">
        <span className="tabular-nums">
          {answered} sur {session.total}
        </span>
        <Link href="/review" className="inline-flex min-h-11 items-center underline underline-offset-4 hover:text-ink">
          Continuer plus tard
        </Link>
      </div>
      <progress
        aria-label="Avancement de la session"
        max={session.total}
        value={answered}
        className="mt-1 mb-8 block h-2 w-full appearance-none overflow-hidden rounded-full bg-sunken [&::-moz-progress-bar]:bg-primary [&::-webkit-progress-bar]:bg-sunken [&::-webkit-progress-value]:bg-primary"
      />
      {step.kind === "discover" ? (
        <div className="space-y-6">
          <h1 ref={heading} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
            Nouveau mot
          </h1>
          <WordCard item={step.item} accent={accent} />
          <Button type="button" onClick={() => advance()} className="w-full sm:w-auto">
            Continuer
          </Button>
        </div>
      ) : outcome === null ? (
        <ExerciseView
          key={index}
          item={step.item}
          exercise={step.exercise}
          accent={accent}
          headingRef={heading}
          onAnswer={setAnswer}
        />
      ) : (
        <div className="space-y-6">
          <h1
            ref={heading}
            tabIndex={-1}
            className={cn("text-xl font-semibold outline-none", outcome === "wrong" ? "text-danger" : "text-primary")}
          >
            {VERDICTS[outcome]}
          </h1>
          {answer?.text && outcome !== "right" && (
            <div className="rounded-xl bg-sunken px-4 py-3">
              <p className="text-base text-muted">Ta réponse</p>
              <p lang="en" className="font-semibold wrap-break-word whitespace-pre-line">
                {answer.text}
              </p>
            </div>
          )}
          {/* Réponse juste : on peut enchaîner sans faire défiler la fiche. */}
          {isRight ? (
            <>
              <p className="text-2xl font-semibold">
                <span lang="en">{step.item.lemma}</span> : {step.item.translation}
              </p>
              {next}
              <WordCard item={step.item} accent={accent} />
            </>
          ) : (
            <>
              <WordCard item={step.item} accent={accent} />
              {next}
            </>
          )}
        </div>
      )}
    </div>
  );
}

type RatingButtonsProps = {
  item: ReviewItem;
  outcome: Outcome;
  saving: Rating | null;
  onRate: (rating: Rating) => void;
};

/** Chaque bouton annonce quand le mot reviendra. Une réponse fausse ne peut pas être « connue ». */
function RatingButtons({ item, outcome, saving, onRate }: RatingButtonsProps) {
  const ratings = RATINGS.filter(({ value }) => outcome !== "wrong" || value === "again" || value === "hard");
  const suggested = { right: "good", almost: "hard", wrong: "again", open: null }[outcome];
  return (
    <div role="group" aria-labelledby="rating-title">
      <h2 id="rating-title" className="mb-3 font-semibold">
        Et toi, tu le connaissais ?
      </h2>
      <div className="grid grid-cols-2 gap-2">
        {ratings.map(({ value, label }) => (
          <button
            key={value}
            type="button"
            disabled={saving !== null}
            aria-busy={saving === value || undefined}
            onClick={() => onRate(value)}
            className={buttonClass(value === suggested ? "primary" : "secondary", "min-h-16 flex-col gap-0 px-3 py-2 leading-tight")}
          >
            {label}
            <span className="text-sm font-normal">{describeInterval(item.intervals[value])}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
