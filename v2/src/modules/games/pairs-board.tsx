"use client";

import { useEffect, useEffectEvent, useState, type Ref } from "react";
import { cn } from "@/lib/cn";
import { Petals } from "@/modules/play/petals";
import { playCue } from "@/modules/play/sounds";
import type { GameWord, PairBoard } from "./domain";

type Side = "en" | "fr";
type Pick = { side: Side; id: string };

type PairsBoardProps = {
  board: PairBoard;
  headingRef?: Ref<HTMLHeadingElement>;
  /** Appelé une fois le tableau vide, avec les mots ratés. */
  onCleared: (missed: GameWord[]) => void;
};

/** Un tableau de mots à relier à leur traduction. */
export function PairsBoard({ board: { words, right }, headingRef, onCleared }: PairsBoardProps) {
  const [found, setFound] = useState<string[]>([]);
  const [picked, setPicked] = useState<Pick | null>(null);
  const [wrong, setWrong] = useState<Pick[]>([]);
  const [missed, setMissed] = useState<GameWord[]>([]);
  const isCleared = found.length === words.length;

  const finish = useEffectEvent(() => onCleared(missed));
  useEffect(() => {
    if (!isCleared) return;
    const timer = setTimeout(finish, 600);
    return () => clearTimeout(timer);
  }, [isCleared]);

  useEffect(() => {
    if (wrong.length === 0) return;
    const timer = setTimeout(() => setWrong([]), 600);
    return () => clearTimeout(timer);
  }, [wrong]);

  const choose = (choice: Pick) => {
    if (found.includes(choice.id)) return;
    setWrong([]);
    if (!picked || picked.side === choice.side) {
      setPicked(picked?.id === choice.id ? null : choice);
      return;
    }
    setPicked(null);
    if (picked.id !== choice.id) {
      playCue("wrong");
      setWrong([picked, choice]);
      const word = words.find(({ word_id }) => word_id === (choice.side === "en" ? choice : picked).id)!;
      setMissed([...missed, word]);
      return;
    }
    const all = [...found, choice.id];
    playCue("right", all.length);
    setFound(all);
  };

  const tile = (side: Side, word: GameWord) => {
    const matches = (pick: Pick | null) => pick?.side === side && pick.id === word.word_id;
    const isFound = found.includes(word.word_id);
    const isPicked = matches(picked);
    const isWrong = wrong.some(matches);
    return (
      <button
        key={word.word_id}
        type="button"
        lang={side}
        aria-pressed={isPicked}
        aria-disabled={isFound}
        onClick={() => choose({ side, id: word.word_id })}
        className={cn(
          "relative min-h-16 w-full rounded-xl border px-3 py-2 text-lg leading-tight wrap-break-word transition-colors",
          isFound && "pop border-line bg-primary-soft text-muted",
          isPicked && "border-primary bg-primary font-semibold text-on-primary",
          isWrong && "shake border-danger bg-danger-soft text-danger",
          !isFound && !isPicked && !isWrong && "border-line-strong bg-surface hover:bg-sunken",
        )}
      >
        {side === "en" ? word.lemma : word.translation}
        {isFound && side === "fr" && found.at(-1) === word.word_id && <Petals kind="burst" />}
      </button>
    );
  };

  return (
    <div>
      <h1 ref={headingRef} tabIndex={-1} className="mb-4 text-lg font-semibold text-muted outline-none">
        Relie chaque mot à sa traduction.
      </h1>
      <div className="grid grid-cols-2 gap-3 sm:gap-6">
        <div role="group" aria-label="Mots anglais" className="grid auto-rows-fr gap-3">
          {words.map((word) => tile("en", word))}
        </div>
        <div role="group" aria-label="Traductions" className="grid auto-rows-fr gap-3">
          {right.map((word) => tile("fr", word))}
        </div>
      </div>
      <p role="status" className="sr-only">
        {wrong.length > 0 ? "Ces deux mots ne vont pas ensemble." : `${found.length} paires trouvées sur ${words.length}.`}
      </p>
    </div>
  );
}
