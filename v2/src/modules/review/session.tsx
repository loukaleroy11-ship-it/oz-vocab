"use client";

import { Check } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { cn } from "@/lib/cn";
import { useLimits } from "@/modules/limits/use-limits";
import { markFinished } from "@/modules/play/finish";
import { Petals } from "@/modules/play/petals";
import { SoundToggle } from "@/modules/play/sound-toggle";
import { playCue } from "@/modules/play/sounds";
import type { Accent } from "@/modules/vocabulary/domain";
import { submitKnownWord, submitReview } from "./actions";
import { buildSteps, describeInterval, RATINGS, retryStep, withoutListening, type Rating, type ReviewItem } from "./domain";
import { ExerciseView, type Answer, type Outcome } from "./exercise";
import type { ReviewSession } from "./queries";
import { WordCard } from "./word-card";

const VERDICTS: Record<Outcome, string> = {
  right: "C'est juste.",
  almost: "C'est juste, à une lettre près. Regarde l'orthographe.",
  wrong: "Pas encore. Voici la réponse.",
  open: "Compare avec la fiche. L'idée est-elle la même ?",
};

/** Une note, ou « known » pour un mot déjà acquis, qui ne doit plus revenir. */
type Choice = Rating | "known";

export function ReviewRunner({ session, accent, user }: { session: ReviewSession; accent: Accent; user: string }) {
  const router = useRouter();
  const [steps, setSteps] = useState(() => buildSteps(session.items));
  const [index, setIndex] = useState(0);
  const [answered, setAnswered] = useState(session.total - session.items.length);
  const [answer, setAnswer] = useState<Answer | null>(null);
  const outcome = answer?.outcome ?? null;
  const [streak, setStreak] = useState(0);
  const { limits, change } = useLimits(user);
  const isSilent = limits.cannotListen;
  const [saving, setSaving] = useState<Choice | null>(null);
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
    if (index === 0 && outcome === null && !isSilent) return;
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, [index, outcome, isSilent]);

  const step = steps[index];
  const planned = step.kind === "exercise" ? step.exercise : null;
  const exercise = planned && isSilent ? withoutListening(planned) : planned;

  const receive = (given: Answer) => {
    setAnswer(given);
    if (given.outcome === "open") return;
    const reached = given.outcome === "wrong" ? 0 : streak + 1;
    setStreak(reached);
    playCue(reached === 0 ? "wrong" : "right", reached);
  };

  const advance = (all = steps) => {
    if (index + 1 >= all.length) {
      markFinished(session.id);
      router.push(`/review/${session.id}`);
      return;
    }
    setIndex(index + 1);
    setAnswer(null);
  };

  const rate = async (rating: Choice) => {
    if (step.kind !== "exercise" || exercise === null || outcome === null) return;
    setSaving(rating);
    setHasFailed(false);
    const sent = {
      session: session.id,
      word: step.item.id,
      exercise,
      correct: outcome === "open" ? null : outcome !== "wrong",
      response_ms: Date.now() - clock.current,
      operation: operation.current,
    };
    const sending = rating === "known" ? submitKnownWord(sent, step.item.word_id) : submitReview({ ...sent, rating });
    const result = await sending.catch(() => "failed" as const);
    setSaving(null);
    if (result === "failed") {
      setHasFailed(true);
      return;
    }
    clock.current = Date.now();
    setAnswered(answered + 1);
    const next = rating === "again" && result === "saved" ? [...steps, retryStep(step.item, exercise)] : steps;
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
        <div className="flex items-center gap-2">
          <SoundToggle />
          <Link href="/review" className="inline-flex min-h-11 items-center underline underline-offset-4 hover:text-ink">
            Continuer plus tard
          </Link>
        </div>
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
        <div className="space-y-6">
          <ExerciseView
            key={`${index}-${exercise}`}
            item={step.item}
            exercise={exercise!}
            accent={accent}
            headingRef={heading}
            onAnswer={receive}
            onCannotListen={() => change({ cannotListen: true })}
          />
          {exercise !== planned && (
            <p className="text-base text-muted">
              Question posée à l&apos;écrit, car tu ne peux pas écouter.{" "}
              <button
                type="button"
                onClick={() => change({ cannotListen: false })}
                className="inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4"
              >
                Remettre l&apos;écoute
              </button>
            </p>
          )}
        </div>
      ) : (
        <div className="space-y-6">
          <div className="flex items-center gap-3">
            {isRight && (
              <span className="pop relative grid size-12 shrink-0 place-items-center rounded-full bg-accent text-[#10231d]">
                <Check aria-hidden className="size-7" strokeWidth={3} />
                <Petals key={index} kind="burst" />
              </span>
            )}
            <div>
              <h1
                ref={heading}
                tabIndex={-1}
                className={cn("text-xl font-semibold outline-none", outcome === "wrong" ? "text-danger" : "text-primary")}
              >
                {VERDICTS[outcome]}
              </h1>
              {isRight && streak >= 3 && <p className="font-semibold">{streak} bonnes réponses d&apos;affilée !</p>}
            </div>
          </div>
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
  saving: Choice | null;
  onRate: (rating: Choice) => void;
};

/** Chaque bouton annonce quand le mot reviendra. Une réponse fausse ne peut pas être « connue ». */
function RatingButtons({ item, outcome, saving, onRate }: RatingButtonsProps) {
  const choices: Array<{ value: Choice; label: string; when: string }> = RATINGS.filter(({ value }) =>
    outcome === "wrong" ? value === "again" || value === "hard" : value !== "hard",
  ).map(({ value, label }) => ({ value, label, when: describeInterval(item.intervals[value]) }));
  if (outcome !== "wrong") choices.push({ value: "known", label: "Mot déjà acquis", when: "ne revient plus" });
  const suggested = { right: "good", almost: "good", wrong: "again", open: null }[outcome];
  return (
    <div role="group" aria-labelledby="rating-title">
      <h2 id="rating-title" className="mb-3 font-semibold">
        Et toi, tu le connaissais ?
      </h2>
      <div className="grid grid-cols-2 gap-2">
        {choices.map(({ value, label, when }) => (
          <button
            key={value}
            type="button"
            disabled={saving !== null}
            aria-busy={saving === value || undefined}
            onClick={() => onRate(value)}
            className={buttonClass(value === suggested ? "primary" : "secondary", "min-h-16 flex-col gap-0 px-3 py-2 leading-tight")}
          >
            {label}
            <span className="text-sm font-normal">{when}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
