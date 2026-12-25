import { useId } from "react";

type ChoiceGroupProps = {
  legend: string;
  hint?: string;
  name: string;
  options: ReadonlyArray<{ value: string; label: string }>;
  multiple?: boolean;
  defaultValue?: string | readonly string[];
  error?: string;
};

/** Choix unique (boutons radio) ou multiple (cases à cocher), utilisable au clavier. */
export function ChoiceGroup({
  legend,
  hint,
  name,
  options,
  multiple,
  defaultValue,
  error,
}: ChoiceGroupProps) {
  const id = useId();
  const isDefault = (value: string) =>
    Array.isArray(defaultValue) ? defaultValue.includes(value) : defaultValue === value;

  return (
    <fieldset aria-describedby={error ? `${id}-error` : undefined}>
      <legend className="font-semibold">{legend}</legend>
      {hint && <p className="text-base text-muted">{hint}</p>}
      <div className="mt-2 flex flex-wrap gap-2">
        {options.map((option) => (
          <label
            key={option.value}
            className="inline-flex min-h-11 cursor-pointer items-center rounded-xl border border-line-strong bg-surface px-4 transition-colors hover:bg-sunken has-checked:border-primary has-checked:bg-primary-soft has-checked:font-semibold has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-primary"
          >
            <input
              type={multiple ? "checkbox" : "radio"}
              name={name}
              value={option.value}
              defaultChecked={isDefault(option.value)}
              className="sr-only"
            />
            {option.label}
          </label>
        ))}
      </div>
      {error && (
        <p id={`${id}-error`} className="mt-1.5 text-base text-danger">
          {error}
        </p>
      )}
    </fieldset>
  );
}
