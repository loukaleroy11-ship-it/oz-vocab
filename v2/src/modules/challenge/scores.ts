"use client";

import { useSyncExternalStore } from "react";
import { addScore, parseScores } from "./domain";

const listeners = new Set<() => void>();
// Une clé par personne : plusieurs comptes peuvent partager le même appareil.
const storageKey = (user: string) => `oz-defi:${user}`;

const read = (user: string) => {
  try {
    return localStorage.getItem(storageKey(user));
  } catch {
    return null;
  }
};

export function useScores(user: string) {
  const text = useSyncExternalStore(
    (onChange) => {
      listeners.add(onChange);
      return () => listeners.delete(onChange);
    },
    () => read(user),
    () => null,
  );
  return parseScores(text);
}

/** Enregistre le score et dit s'il bat l'ancien record. */
export function saveScore(user: string, day: string, score: number) {
  const previous = parseScores(read(user));
  try {
    localStorage.setItem(storageKey(user), JSON.stringify(addScore(previous, day, score)));
  } catch {
    // Stockage refusé par le navigateur : le score reste affiché, mais ne sera pas gardé.
  }
  listeners.forEach((notify) => notify());
  return previous !== null && score > previous.record;
}
