"use client";

import { useSyncExternalStore } from "react";

/** Petits sons de jeu, fabriqués par le navigateur : aucun fichier à télécharger. */
export type Cue = "right" | "wrong" | "finish";

const STORAGE_KEY = "oz-sons";
const listeners = new Set<() => void>();
let context: AudioContext | undefined;

const isMuted = () => {
  try {
    return localStorage.getItem(STORAGE_KEY) === "non";
  } catch {
    return false;
  }
};

export function useSounds() {
  const muted = useSyncExternalStore(
    (onChange) => {
      listeners.add(onChange);
      return () => listeners.delete(onChange);
    },
    isMuted,
    () => false,
  );
  const toggle = () => {
    try {
      localStorage.setItem(STORAGE_KEY, muted ? "oui" : "non");
    } catch {
      // Stockage refusé par le navigateur : le réglage ne peut pas être gardé.
    }
    listeners.forEach((notify) => notify());
  };
  return { isOn: !muted, toggle };
}

/** Une note douce, qui s'éteint d'elle-même. */
function note(audio: AudioContext, frequency: number, delay: number, length: number, volume: number) {
  const start = audio.currentTime + delay;
  const oscillator = audio.createOscillator();
  const gain = audio.createGain();
  oscillator.type = "triangle";
  oscillator.frequency.value = frequency;
  gain.gain.setValueAtTime(0, start);
  gain.gain.linearRampToValueAtTime(volume, start + 0.015);
  gain.gain.exponentialRampToValueAtTime(0.0001, start + length);
  oscillator.connect(gain).connect(audio.destination);
  oscillator.start(start);
  oscillator.stop(start + length);
}

// Gamme pentatonique : la note monte avec la série, et sonne juste à chaque fois.
const SCALE = [523.25, 587.33, 659.25, 783.99, 880, 1046.5];

/** « streak » : nombre de bonnes réponses d'affilée, celle-ci comprise. */
export function playCue(cue: Cue, streak = 1) {
  if (isMuted() || typeof AudioContext === "undefined") return;
  try {
    context ??= new AudioContext();
    // Safari met le son en pause quand on quitte la page.
    if (context.state !== "running") void context.resume().catch(() => {});
    if (cue === "right") {
      const base = SCALE[Math.min(streak, SCALE.length) - 1];
      note(context, base, 0, 0.18, 0.16);
      note(context, base * 1.5, 0.08, 0.32, 0.14);
    } else if (cue === "wrong") {
      note(context, 220, 0, 0.22, 0.12);
    } else {
      [523.25, 659.25, 783.99, 1046.5].forEach((frequency, place) =>
        note(context!, frequency, place * 0.12, place === 3 ? 0.9 : 0.3, 0.15),
      );
    }
  } catch (error) {
    // Un son de jeu manquant ne doit jamais bloquer une réponse.
    console.warn("Son de jeu indisponible", error);
  }
}
