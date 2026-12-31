"use client";

import { Volume2 } from "lucide-react";
import { useState } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import { ACCENT_LABELS, type Accent } from "./domain";
import { speak, useVoices } from "./speech";

export function useListen() {
  useVoices();
  const [message, setMessage] = useState("");
  const listen = async (text: string, accent: Accent, rate?: number) => {
    const result = await speak(text, accent, rate);
    if ("problem" in result) setMessage(result.problem);
    else if (result.accent !== accent) {
      setMessage(
        `L'accent ${ACCENT_LABELS[accent]} n'est pas disponible ici : tu entends l'accent ${ACCENT_LABELS[result.accent]}.`,
      );
    } else setMessage("");
  };
  return { listen, message };
}

type PronunciationProps = {
  /** Accents dans l'ordre d'affichage, avec leur transcription quand elle est connue. */
  items: Array<{ accent: Accent; text: string; ipa: string | null }>;
};

export function Pronunciation({ items }: PronunciationProps) {
  const { listen, message } = useListen();
  return (
    <div>
      <ul className="flex flex-wrap gap-3">
        {items.map(({ accent, text, ipa }) => (
          <li key={accent}>
            <button
              type="button"
              onClick={() => listen(text, accent)}
              aria-label={`Écouter avec l'accent ${ACCENT_LABELS[accent]}`}
              className={buttonClass("secondary", "min-h-14 justify-start px-4 text-left")}
            >
              <Volume2 aria-hidden className="size-5 shrink-0 text-primary" />
              <span className="leading-tight">
                <span className="block text-sm font-normal text-muted first-letter:uppercase">
                  {ACCENT_LABELS[accent]}
                </span>
                {ipa ? <span lang="en-fonipa">/{ipa}/</span> : "Écouter"}
              </span>
            </button>
          </li>
        ))}
      </ul>
      <p role="status" className="mt-2 text-base text-muted empty:hidden">
        {message}
      </p>
    </div>
  );
}

export function ListenButton({ text, accent }: { text: string; accent: Accent }) {
  const { listen, message } = useListen();
  return (
    <>
      <button
        type="button"
        onClick={() => listen(text, accent)}
        aria-label={`Écouter : ${text}`}
        className="grid size-11 shrink-0 place-items-center rounded-xl text-primary hover:bg-sunken"
      >
        <Volume2 aria-hidden className="size-5" />
      </button>
      <span role="status" className="order-last basis-full text-base text-muted empty:hidden">
        {message}
      </span>
    </>
  );
}

type ListenPromptProps = {
  text: string;
  accent: Accent;
  /** Propose aussi une lecture ralentie, utile pour une phrase. */
  canSlowDown?: boolean;
  onCannotListen: () => void;
};

/** Question posée à l'oral : on écoute autant de fois qu'on veut, ou on dit qu'on ne peut pas. */
export function ListenPrompt({ text, accent, canSlowDown = false, onCannotListen }: ListenPromptProps) {
  const { listen, message } = useListen();
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" onClick={() => listen(text, accent)} className={buttonClass("primary", "min-h-16 px-8 text-lg")}>
          <Volume2 aria-hidden className="size-6" />
          Écouter
        </button>
        {canSlowDown && (
          <Button type="button" variant="secondary" onClick={() => listen(text, accent, 0.75)}>
            Plus lentement
          </Button>
        )}
        <Button type="button" variant="secondary" onClick={onCannotListen}>
          Je ne peux pas écouter
        </Button>
      </div>
      <p role="status" className="text-base text-muted empty:hidden">
        {message}
      </p>
    </div>
  );
}
