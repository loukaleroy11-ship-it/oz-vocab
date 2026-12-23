import { useId, type ReactNode } from "react";
import { cn } from "@/lib/cn";

type PanelProps = {
  title: string;
  description?: string;
  className?: string;
  children: ReactNode;
};

export function Panel({ title, description, className, children }: PanelProps) {
  const id = useId();
  return (
    <section
      aria-labelledby={id}
      className={cn("rounded-2xl border border-line bg-surface p-5 sm:p-6", className)}
    >
      <h2 id={id} className="text-xl font-semibold">
        {title}
      </h2>
      {description && <p className="mt-1 text-muted">{description}</p>}
      <div className="mt-5">{children}</div>
    </section>
  );
}
