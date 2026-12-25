export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" aria-hidden className={className}>
      <rect width="64" height="64" rx="16" fill="#0b5a46" />
      <circle cx="23" cy="32" r="11" fill="none" stroke="#f2b632" strokeWidth="7" />
      <path d="M41 24.5h13L41.5 39.5H54" fill="none" stroke="#fff" strokeWidth="6" strokeLinejoin="round" strokeLinecap="round" />
    </svg>
  );
}

export function Logo() {
  return (
    <span className="inline-flex items-center gap-2.5 font-display text-xl font-bold tracking-tight">
      <LogoMark className="size-9" />
      Oz Vocab
    </span>
  );
}
