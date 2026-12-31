"use client";

import { useEffect, useRef, useState, useSyncExternalStore } from "react";
import { hush } from "@/modules/vocabulary/speech";

/** Une phrase du catalogue dure quelques secondes : au-delà, le micro se coupe seul. */
const MAX_DURATION = 15_000;

let isGivenUp = false;
const listeners = new Set<() => void>();
const subscribe = (onChange: () => void) => {
  listeners.add(onChange);
  return () => listeners.delete(onChange);
};
const canRecord = () => !isGivenUp && Boolean(navigator.mediaDevices?.getUserMedia) && "MediaRecorder" in window;

/** Faux si l'appareil ne sait pas enregistrer, ou si le micro a déjà fait défaut depuis l'ouverture du site. */
export const useMicrophone = () => useSyncExternalStore(subscribe, canRecord, () => true);

export function giveUpMicrophone() {
  isGivenUp = true;
  listeners.forEach((notify) => notify());
}

type Recording =
  | { state: "idle" | "asking" | "recording" }
  | { state: "done"; url: string }
  | { state: "failed"; problem: string };

const problemOf = (error: unknown) => {
  const name = error instanceof DOMException ? error.name : "";
  if (name === "NotAllowedError") {
    return "Le micro est refusé pour ce site. Tu peux l'autoriser dans les réglages du navigateur, puis réessayer.";
  }
  if (name === "NotFoundError") return "Aucun micro n'a été trouvé sur cet appareil.";
  return "Le micro ne répond pas. Une autre application l'utilise peut-être.";
};

/** Enregistre la voix dans la mémoire de la page, sans jamais l'envoyer. */
export function useRecorder() {
  const [recording, setRecording] = useState<Recording>({ state: "idle" });
  const recorder = useRef<MediaRecorder | null>(null);
  const url = useRef<string | null>(null);
  const isGone = useRef(false);

  const release = () => {
    recorder.current?.stream.getTracks().forEach((track) => track.stop());
    recorder.current = null;
    if (url.current) URL.revokeObjectURL(url.current);
    url.current = null;
  };
  useEffect(() => {
    isGone.current = false;
    return () => {
      isGone.current = true;
      hush();
      release();
    };
  }, []);

  const start = async () => {
    hush();
    release();
    setRecording({ state: "asking" });
    let stream: MediaStream | undefined;
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      const current = new MediaRecorder(stream);
      const opened = stream;
      const close = () => opened.getTracks().forEach((track) => track.stop());
      // La page a pu se fermer pendant la demande d'autorisation.
      if (isGone.current) return close();
      const parts: Blob[] = [];
      const limit = setTimeout(() => current.state === "recording" && current.stop(), MAX_DURATION);
      current.ondataavailable = ({ data }) => parts.push(data);
      current.onstop = () => {
        clearTimeout(limit);
        // Micro coupé tout de suite : sur iPhone, le son sortirait sinon par l'écouteur.
        close();
        if (isGone.current) return;
        const sound = new Blob(parts, { type: current.mimeType });
        if (sound.size === 0) {
          setRecording({ state: "failed", problem: "Rien n'a été enregistré. Réessaie." });
          return;
        }
        url.current = URL.createObjectURL(sound);
        setRecording({ state: "done", url: url.current });
      };
      current.start();
      recorder.current = current;
      setRecording({ state: "recording" });
    } catch (error) {
      stream?.getTracks().forEach((track) => track.stop());
      if (!isGone.current) setRecording({ state: "failed", problem: problemOf(error) });
    }
  };
  const stop = () => {
    if (recorder.current?.state === "recording") recorder.current.stop();
  };
  return { recording, start, stop };
}
