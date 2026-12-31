"use client";

import { useEffect, useSyncExternalStore } from "react";
import { Petals } from "./petals";
import { playCue } from "./sounds";

const STORAGE_KEY = "oz-session-finie";

/** À appeler quand la dernière réponse est donnée, juste avant d'ouvrir le bilan. */
export function markFinished(session: string) {
  try {
    sessionStorage.setItem(STORAGE_KEY, session);
  } catch {
    // Sans stockage, le bilan s'affiche simplement sans fête.
  }
}

const readFinished = () => {
  try {
    return sessionStorage.getItem(STORAGE_KEY);
  } catch {
    return null;
  }
};
const subscribe = () => () => {};

/** Fête la fin d'une session une seule fois : rouvrir un ancien bilan reste calme. */
export function FinishParty({ session }: { session: string }) {
  const isFresh = useSyncExternalStore(subscribe, () => readFinished() === session, () => false);
  useEffect(() => {
    if (!isFresh) return;
    playCue("finish");
    const forget = setTimeout(() => sessionStorage.removeItem(STORAGE_KEY), 1000);
    return () => clearTimeout(forget);
  }, [isFresh, session]);
  return isFresh ? <Petals kind="rain" /> : null;
}
