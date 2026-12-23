import { ArrowLeft } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";

export function BackLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <Link href={href} className="mb-4 inline-flex min-h-11 items-center gap-2 text-muted hover:text-ink">
      <ArrowLeft aria-hidden className="size-5" />
      {children}
    </Link>
  );
}
