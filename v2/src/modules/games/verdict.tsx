"use client";

import { useEffect, useRef, type ReactNode } from "react";
import { cn } from "@/lib/cn";
import { Petals } from "@/modules/play/petals";

/** Titre d'une correction. Il prend le focus pour que le lecteur d'écran l'annonce. */
export function Verdict({ isRight, children }: { isRight: boolean; children: ReactNode }) {
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    window.scrollTo(0, 0);
    heading.current?.focus({ preventScroll: true });
  }, []);
  return (
    <h1
      ref={heading}
      tabIndex={-1}
      className={cn("relative w-fit text-xl font-semibold outline-none", isRight && "text-primary")}
    >
      {children}
      {isRight && <Petals kind="burst" />}
    </h1>
  );
}
