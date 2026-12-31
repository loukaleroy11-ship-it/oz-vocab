"use client";

import { useEffect, useRef } from "react";
import { createPortal } from "react-dom";

type Petal = { x: number; y: number; vx: number; vy: number; size: number; angle: number; spin: number; isLeaf: boolean; color: string };

const POMPONS = ["#f2b632", "#ffd15c", "#e09a12"];
const LEAVES = ["#0b5a46", "#5fa888", "#8fc7a9"];
const pick = <T,>(items: T[]) => items[Math.floor(Math.random() * items.length)];

function createPetals(kind: "burst" | "rain", width: number, height: number, origin: { x: number; y: number }): Petal[] {
  const count = kind === "burst" ? 18 : Math.min(110, Math.round(width / 9));
  return Array.from({ length: count }, () => {
    const isLeaf = Math.random() < 0.4;
    const direction = Math.random() * Math.PI * 2;
    const speed = 120 + Math.random() * 200;
    return {
      x: kind === "burst" ? origin.x : Math.random() * width,
      y: kind === "burst" ? origin.y : -Math.random() * height * 0.7,
      vx: kind === "burst" ? Math.cos(direction) * speed : (Math.random() - 0.5) * 60,
      vy: kind === "burst" ? Math.sin(direction) * speed - 120 : 90 + Math.random() * 110,
      size: isLeaf ? 9 + Math.random() * 6 : 4 + Math.random() * 5,
      angle: direction,
      spin: (Math.random() - 0.5) * 6,
      isLeaf,
      color: pick(isLeaf ? LEAVES : POMPONS),
    };
  });
}

function draw(paint: CanvasRenderingContext2D, petal: Petal) {
  paint.fillStyle = petal.color;
  paint.beginPath();
  if (petal.isLeaf) paint.ellipse(petal.x, petal.y, petal.size, petal.size / 3, petal.angle, 0, Math.PI * 2);
  else paint.arc(petal.x, petal.y, petal.size, 0, Math.PI * 2);
  paint.fill();
}

/**
 * Pompons de mimosa et feuilles d'eucalyptus. « burst » jaillit de l'endroit où le composant
 * est placé, « rain » tombe sur tout l'écran. À afficher seulement dans le navigateur, après une action. Rien ne bouge si l'appareil demande moins d'animations.
 */
export function Petals({ kind }: { kind: "burst" | "rain" }) {
  const anchor = useRef<HTMLSpanElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const surface = canvas.current;
    const paint = surface?.getContext("2d");
    if (!surface || !paint || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const [width, height] = [window.innerWidth, window.innerHeight];
    const ratio = Math.min(window.devicePixelRatio, 2);
    surface.width = width * ratio;
    surface.height = height * ratio;
    paint.scale(ratio, ratio);
    const box = anchor.current!.getBoundingClientRect();
    const petals = createPetals(kind, width, height, { x: box.left + box.width / 2, y: box.top + box.height / 2 });
    const duration = kind === "burst" ? 900 : 4500;
    const start = performance.now();
    let last = start;
    let frame = 0;
    const tick = (now: number) => {
      const elapsed = now - start;
      const seconds = Math.min((now - last) / 1000, 0.05);
      last = now;
      paint.clearRect(0, 0, width, height);
      if (elapsed >= duration) return;
      paint.globalAlpha = Math.min(1, ((duration - elapsed) / duration) * 2.5);
      for (const petal of petals) {
        if (kind === "burst") petal.vy += 520 * seconds;
        petal.x += petal.vx * seconds;
        petal.y += petal.vy * seconds;
        petal.angle += petal.spin * seconds;
        draw(paint, petal);
      }
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [kind]);

  return (
    <>
      <span ref={anchor} aria-hidden className="pointer-events-none absolute inset-0" />
      {/* Hors de l'élément animé, sinon le dessin resterait enfermé dedans. */}
      {createPortal(<canvas ref={canvas} aria-hidden className="pointer-events-none fixed inset-0 z-20 size-full" />, document.body)}
    </>
  );
}
