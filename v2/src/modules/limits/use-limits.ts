"use client";

import { useMemo, useState, useSyncExternalStore } from "react";
import { parseLimits, type Limits } from "./domain";

const listeners = new Set<() => void>();
// Gardé sur l'appareil : on peut manquer de son sur l'ordinateur et pas sur le téléphone.
// Une clé par personne, car plusieurs comptes peuvent partager le même appareil.
const storageKey = (user: string) => `oz-limites:${user}`;

const read = (user: string) => {
  try {
    return localStorage.getItem(storageKey(user));
  } catch {
    return null;
  }
};

export function useLimits(user: string) {
  const stored = useSyncExternalStore(
    (onChange) => {
      listeners.add(onChange);
      return () => listeners.delete(onChange);
    },
    () => read(user),
    () => null,
  );
  // Si le navigateur refuse le stockage, le choix vaut au moins pour la page ouverte.
  const [unsaved, setUnsaved] = useState<Limits | null>(null);
  const limits = useMemo(() => unsaved ?? parseLimits(stored), [unsaved, stored]);
  const change = (changes: Partial<Limits>) => {
    const next = { ...limits, ...changes };
    try {
      localStorage.setItem(storageKey(user), JSON.stringify(next));
      setUnsaved(null);
    } catch {
      setUnsaved(next);
    }
    listeners.forEach((notify) => notify());
  };
  return { limits, change };
}
