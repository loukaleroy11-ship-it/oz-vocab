"use client";

import { useSyncExternalStore } from "react";
import { pickVoice, type Accent } from "./domain";

/** Prononciation par les voix installées sur l'appareil : gratuite et utilisable sans connexion. */
const isSupported = () => typeof window !== "undefined" && "speechSynthesis" in window;

export type SpeechResult = { accent: Accent } | { problem: string };

export function speak(text: string, accent: Accent): SpeechResult {
  if (!isSupported()) return { problem: "Ce navigateur ne sait pas lire un texte à voix haute." };
  const picked = pickVoice(window.speechSynthesis.getVoices(), accent);
  if (!picked) return { problem: "Aucune voix anglaise n'est installée sur cet appareil." };
  const utterance = new SpeechSynthesisUtterance(text);
  utterance.voice = picked.voice;
  utterance.lang = picked.voice.lang;
  utterance.rate = 0.9;
  window.speechSynthesis.cancel();
  window.speechSynthesis.speak(utterance);
  return { accent: picked.accent };
}

function subscribe(onChange: () => void) {
  if (!isSupported()) return () => {};
  // Certains navigateurs ne chargent leurs voix qu'après cette première demande.
  window.speechSynthesis.getVoices();
  window.speechSynthesis.addEventListener?.("voiceschanged", onChange);
  return () => window.speechSynthesis.removeEventListener?.("voiceschanged", onChange);
}

/** Prépare la liste des voix dès l'ouverture de la page, pour que le premier appui fonctionne. */
export function useVoices() {
  useSyncExternalStore(
    subscribe,
    () => (isSupported() ? window.speechSynthesis.getVoices().length : 0),
    () => 0,
  );
}
