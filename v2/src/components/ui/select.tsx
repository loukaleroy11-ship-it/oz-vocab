import { ChevronDown } from "lucide-react";
import { useId, type ComponentProps } from "react";
import { cn } from "@/lib/cn";

type SelectProps = Omit<ComponentProps<"select">, "id"> & {
  label: string;
  options: ReadonlyArray<{ value: string; label: string }>;
  /** Choix vide, affiché en premier. */
  emptyLabel?: string;
  error?: string;
};

export function Select({ label, options, emptyLabel, error, className, ...props }: SelectProps) {
  const id = useId();
  return (
    <div className={className}>
      <label htmlFor={id} className="mb-1.5 block font-semibold">
        {label}
      </label>
      <div className="relative">
        <select
          {...props}
          id={id}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-error` : undefined}
          className={cn(
            "min-h-12 w-full appearance-none truncate rounded-xl border bg-surface pr-8 pl-3 sm:pr-11 sm:pl-4",
            error ? "border-danger" : "border-line-strong",
          )}
        >
          {emptyLabel && <option value="">{emptyLabel}</option>}
          {options.map((option) => (
            <option key={option.value} value={option.value}>
              {option.label}
            </option>
          ))}
        </select>
        <ChevronDown aria-hidden className="pointer-events-none absolute top-1/2 right-2 size-5 sm:right-4 -translate-y-1/2 text-muted" />
      </div>
      {error && (
        <p id={`${id}-error`} className="mt-1.5 text-base text-danger">
          {error}
        </p>
      )}
    </div>
  );
}
