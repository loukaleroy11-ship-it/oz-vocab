/** Une branche de mimosa : une fleur ouverte par bonne réponse, un bouton pour les autres. */
export function MimosaBranch({ open, total }: { open: number; total: number }) {
  if (total === 0) return null;
  const spread = 340 / total;
  const radius = Math.max(4, Math.min(13, spread * 0.62));
  const flowers = Array.from({ length: total }, (_, place) => {
    const x = 34 + spread * (place + 0.5);
    const stem = 72 - Math.sin(((x - 20) / 360) * Math.PI) * 22;
    const side = place % 2 === 0 ? -1 : 1;
    return { x, stem, y: stem + side * (radius + 12), isOpen: place < open };
  });
  return (
    <svg viewBox="0 0 400 116" aria-hidden className="block w-full max-w-lg overflow-visible">
      <path d="M12 74 Q200 28 390 74" fill="none" className="stroke-primary" strokeWidth="3" strokeLinecap="round" />
      {flowers.map(({ x, y, stem, isOpen }, place) => (
        <g key={place}>
          <path d={`M${x} ${stem} L${x} ${y}`} className="stroke-primary" strokeWidth="1.5" />
          {isOpen ? (
            <g className="bloom" style={{ animationDelay: `${Math.min(place * 90, 1800)}ms` }}>
              <circle cx={x} cy={y} r={radius} className="fill-accent" />
              <circle
                cx={x}
                cy={y}
                r={radius}
                fill="none"
                className="stroke-accent"
                strokeWidth={radius * 0.45}
                strokeDasharray={`1 ${radius * 0.32}`}
              />
            </g>
          ) : (
            <circle cx={x} cy={y} r={radius * 0.45} className="fill-surface stroke-line-strong" strokeWidth="1.5" />
          )}
        </g>
      ))}
    </svg>
  );
}
