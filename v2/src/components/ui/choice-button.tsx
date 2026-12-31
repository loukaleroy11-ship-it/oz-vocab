import type { ComponentProps } from "react";
import { cn } from "@/lib/cn";

/** Proposition d'une question à choix. */
export function ChoiceButton({ className, ...props }: ComponentProps<"button">) {
  return (
    <button
      type="button"
      {...props}
      className={cn(
        "min-h-14 rounded-xl border border-line-strong bg-surface px-4 py-3 text-left text-lg wrap-break-word transition-colors hover:bg-sunken",
        className,
      )}
    />
  );
}
