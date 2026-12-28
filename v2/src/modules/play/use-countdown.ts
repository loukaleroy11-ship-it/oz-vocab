"use client";

import { useEffect, useEffectEvent, useState } from "react";

/** Compte à rebours en secondes, lancé à l'affichage. */
export function useCountdown(duration: number, onEnd: () => void) {
  const [left, setLeft] = useState(duration);
  const stop = useEffectEvent(onEnd);
  useEffect(() => {
    // L'heure de fin est fixe : le chrono reste juste même si l'onglet passe en arrière-plan.
    const end = Date.now() + duration * 1000;
    const timer = setInterval(() => {
      const seconds = Math.max(0, Math.ceil((end - Date.now()) / 1000));
      setLeft(seconds);
      if (seconds === 0) {
        clearInterval(timer);
        stop();
      }
    }, 200);
    return () => clearInterval(timer);
  }, [duration]);
  return left;
}
