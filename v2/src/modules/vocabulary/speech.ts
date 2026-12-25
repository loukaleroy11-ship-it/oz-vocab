"use client";

import { useSyncExternalStore } from "react";
import { pickVoice, type Accent } from "./domain";
import recordedKeys from "./recorded.json";
import { recordingKey } from "./recording-key.mjs";

export type SpeechResult = { accent: Accent } | { problem: string };

const recorded = new Set(recordedKeys);

// Un seul lecteur pour toute la page : un nouvel appui remplace le son en cours.
let player: HTMLAudioElement | undefined;
// Gardée ici, sinon certains navigateurs l'oublient avant de l'avoir lue.
let utterance: SpeechSynthesisUtterance | undefined;

const synthesis = () =>
  typeof window !== "undefined" && "speechSynthesis" in window ? window.speechSynthesis : undefined;

/**
 * Lit un texte. Le catalogue a ses enregistrements, hébergés par le site. Les voix de
 * l'appareil, absentes ou muettes sur beaucoup d'appareils, ne servent qu'à l'accent
 * australien et aux textes sans enregistrement, comme les mots ajoutés par l'utilisateur.
 */
export async function speak(text: string, accent: Accent): Promise<SpeechResult> {
  player?.pause();
  const speech = synthesis();
  // Annuler sans raison peut faire taire la lecture suivante.
  if (speech?.speaking || speech?.pending) speech.cancel();

  const key = recordingKey(text);
  if (!recorded.has(key)) return readWithDevice(text, accent);
  if (accent === "en-AU" && pickVoice(speech?.getVoices() ?? [], accent)?.accent === accent) {
    const result = await readWithDevice(text, accent);
    if ("accent" in result) return result;
  }
  return playRecording(key, accent === "en-US" ? "en-US" : "en-GB");
}

async function playRecording(key: string, accent: Accent): Promise<SpeechResult> {
  player ??= new Audio();
  player.src = `/audio/${accent}/${key}.mp3`;
  try {
    await player.play();
  } catch (error) {
    // Interrompu par un autre appui : ce n'est pas une panne.
    if (!(error instanceof DOMException && error.name === "AbortError")) {
      console.error("Enregistrement illisible", error);
      return { problem: "Le son ne s'est pas lancé. Vérifie ta connexion et réessaie." };
    }
  }
  return { accent };
}

function readWithDevice(text: string, accent: Accent): Promise<SpeechResult> {
  const speech = synthesis();
  const picked = speech && pickVoice(speech.getVoices(), accent);
  if (!speech || !picked) {
    return Promise.resolve({
      problem: "Ce texte n'a pas d'enregistrement, et cet appareil n'a pas de voix anglaise pour le lire.",
    });
  }
  const current = new SpeechSynthesisUtterance(text);
  utterance = current;
  current.voice = picked.voice;
  current.lang = picked.voice.lang;
  current.rate = 0.9;
  return new Promise((resolve) => {
    const fail = () => resolve({ problem: "La voix de cet appareil n'a pas répondu. Réessaie." });
    current.onstart = () => resolve({ accent: picked.accent });
    // Un autre appui a pris la place : ce n'est pas une panne.
    current.onerror = () => (utterance === current ? fail() : resolve({ accent: picked.accent }));
    // Certains navigateurs restent muets sans signaler d'erreur.
    setTimeout(fail, 3000);
    speech.speak(current);
  });
}

function subscribe(onChange: () => void) {
  const speech = synthesis();
  if (!speech) return () => {};
  // Certains navigateurs ne chargent leurs voix qu'après cette première demande.
  speech.getVoices();
  speech.addEventListener?.("voiceschanged", onChange);
  return () => speech.removeEventListener?.("voiceschanged", onChange);
}

/** Prépare la liste des voix dès l'ouverture de la page, pour que le premier appui fonctionne. */
export function useVoices() {
  useSyncExternalStore(
    subscribe,
    () => synthesis()?.getVoices().length ?? 0,
    () => 0,
  );
}
