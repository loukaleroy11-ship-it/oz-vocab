"use client";

import Link from "next/link";
import { useEffect, useRef } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { Panel } from "@/components/ui/panel";
import { MimosaBranch } from "./mimosa-branch";
import { Petals } from "./petals";

export type MissedWord = { word_id: string; lemma: string; translation: string };

type ResultProps = {
  title: string;
  description: string;
  right: number;
  total: number;
  /** Mots ratés, avec d'éventuelles répétitions. */
  missed: MissedWord[];
  replayLabel?: string;
  onReplay: () => void;
  back: { href: string; label: string };
};

/** Fin d'un jeu : le score, une fleur par bonne réponse, et les mots à revoir. */
export function GameResult({ title, description, right, total, missed, replayLabel = "Rejouer", onReplay, back }: ResultProps) {
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, []);
  return (
    <div className="mx-auto max-w-2xl space-y-6">
      {right > 0 && <Petals kind="rain" />}
      <div>
        <h1 ref={heading} tabIndex={-1} className="text-4xl font-bold tracking-tight outline-none">
          {title}
        </h1>
        <p className="mt-2 text-xl text-muted">{description}</p>
      </div>
      <MimosaBranch open={right} total={total} />
      <div className="flex flex-wrap gap-3">
        <Button onClick={onReplay}>{replayLabel}</Button>
        <Link href={back.href} className={buttonClass("secondary")}>
          {back.label}
        </Link>
      </div>
      {missed.length > 0 && <MissedWords words={missed} />}
    </div>
  );
}

function MissedWords({ words }: { words: MissedWord[] }) {
  const unique = [...new Map(words.map((word) => [word.word_id, word])).values()];
  return (
    <Panel title="Mots à revoir">
      <ul className="divide-y divide-line">
        {unique.map(({ word_id, lemma, translation }) => (
          <li key={word_id}>
            <Link href={`/vocabulary/${word_id}`} className="flex min-h-12 flex-wrap items-center gap-x-3 py-2 hover:underline">
              <span lang="en" className="font-semibold">
                {lemma}
              </span>
              <span className="text-muted">{translation}</span>
            </Link>
          </li>
        ))}
      </ul>
    </Panel>
  );
}
