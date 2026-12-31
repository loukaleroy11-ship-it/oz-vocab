"use client";

import { Mic, Play, RotateCcw, Square } from "lucide-react";
import { useState, type Ref } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import { playSound } from "@/modules/vocabulary/speech";
import type { Sentence } from "./domain";
import { useRecorder } from "./use-recorder";

type SpeakSentenceProps = {
  sentence: Sentence;
  accent: Accent;
  headingRef: Ref<HTMLHeadingElement>;
  onAnswer: (isRight: boolean) => void;
  onCannotSpeak: () => void;
  onNoMicrophone: () => void;
};

/** Expression orale : on se réécoute à côté du modèle, et c'est la personne qui juge. */
export function SpeakSentence({
  sentence,
  accent,
  headingRef,
  onAnswer,
  onCannotSpeak,
  onNoMicrophone,
}: SpeakSentenceProps) {
  const { recording, start, stop } = useRecorder();
  const [problem, setProblem] = useState<string | null>(null);
  const replay = async (url: string) => setProblem(await playSound(url));
  const isBusy = recording.state === "recording" || recording.state === "asking";

  return (
    <div className="space-y-6">
      <h1 ref={headingRef} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
        Dis cette phrase à voix haute.
      </h1>
      <div>
        <div className="flex flex-wrap items-center gap-2">
          <p lang="en" className="font-display text-3xl leading-snug font-bold">
            {sentence.en}
          </p>
          {/* Le micro capterait le modèle. */}
          {!isBusy && <ListenButton text={sentence.en} accent={accent} />}
        </div>
        <p className="mt-2 text-lg text-muted">{sentence.fr}</p>
      </div>

      <p role="status" className="sr-only">
        {recording.state === "recording" && "Enregistrement en cours."}
        {recording.state === "done" && "Enregistrement terminé."}
      </p>
      {recording.state === "done" ? (
        <>
          <div className="flex flex-wrap gap-3">
            <Button variant="secondary" onClick={() => replay(recording.url)}>
              <Play aria-hidden className="size-5" />
              Réécouter ma voix
            </Button>
            <Button variant="secondary" onClick={start}>
              <RotateCcw aria-hidden className="size-5" />
              Recommencer
            </Button>
          </div>
          {problem && <Notice tone="error">{problem}</Notice>}
          <div className="space-y-3">
            <p className="font-semibold">Compare avec le modèle. Est-ce que ça se ressemble ?</p>
            <div className="flex flex-wrap gap-3">
              <Button onClick={() => onAnswer(true)}>Oui, c&apos;est bon</Button>
              <Button variant="secondary" onClick={() => onAnswer(false)}>
                À retravailler
              </Button>
            </div>
          </div>
        </>
      ) : (
        <>
          {recording.state === "failed" && <Notice tone="error">{recording.problem}</Notice>}
          <div className="flex flex-wrap gap-3">
            {recording.state === "recording" ? (
              <Button onClick={stop} className="min-h-16 px-8 text-lg">
                <Square aria-hidden className="size-5 animate-pulse fill-current motion-reduce:animate-none" />
                Arrêter
              </Button>
            ) : (
              <Button onClick={start} disabled={isBusy} className="min-h-16 px-8 text-lg">
                <Mic aria-hidden className="size-6" />
                {recording.state === "failed" ? "Réessayer" : "Parler"}
              </Button>
            )}
            {recording.state === "failed" ? (
              <Button variant="secondary" onClick={onNoMicrophone}>
                Faire un autre exercice
              </Button>
            ) : (
              !isBusy && (
                <Button variant="secondary" onClick={onCannotSpeak}>
                  Je ne peux pas parler
                </Button>
              )
            )}
          </div>
        </>
      )}
      <p className="text-base text-muted">
        Ta voix reste sur cet appareil : elle n&apos;est ni envoyée, ni gardée, ni notée.
      </p>
    </div>
  );
}
