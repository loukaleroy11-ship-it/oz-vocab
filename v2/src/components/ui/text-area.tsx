import { useId, type ComponentProps } from "react";
import { cn } from "@/lib/cn";

type TextAreaProps = Omit<ComponentProps<"textarea">, "id"> & { label: string; error?: string };

export function TextArea({ label, error, className, ...props }: TextAreaProps) {
  const id = useId();
  return (
    <div className={className}>
      <label htmlFor={id} className="mb-1.5 block font-semibold">
        {label}
      </label>
      <textarea
        rows={2}
        {...props}
        id={id}
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${id}-error` : undefined}
        className={cn(
          "block w-full rounded-xl border bg-surface px-4 py-3",
          error ? "border-danger" : "border-line-strong",
        )}
      />
      {error && (
        <p id={`${id}-error`} className="mt-1.5 text-base text-danger">
          {error}
        </p>
      )}
    </div>
  );
}
