import type { ReactNode } from "react";
import { cn } from "@/lib/cn";

export function Notice({ tone, children }: { tone: "success" | "error"; children: ReactNode }) {
  return (
    <div
      role={tone === "error" ? "alert" : "status"}
      className={cn(
        "rounded-xl px-4 py-3",
        tone === "error" ? "bg-danger-soft text-danger" : "bg-primary-soft text-ink",
      )}
    >
      {children}
    </div>
  );
}
