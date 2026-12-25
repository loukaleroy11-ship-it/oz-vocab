"use client";

import { Volume2 } from "lucide-react";
import { useState } from "react";
import { buttonClass } from "@/components/ui/button";
import { ACCENT_LABELS, type Accent } from "./domain";
import { speak, useVoices } from "./speech";

export function useListen() {
  useVoices();
  const [message, setMessage] = useState("");
  const listen = async (text: string, accent: Accent) => {
    const result = await speak(text, accent);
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
