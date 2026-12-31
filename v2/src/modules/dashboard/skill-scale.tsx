import { cn } from "@/lib/cn";
import { CEFR_LEVELS, SKILLS, type SkillLevels } from "./domain";

/** Les six compétences sur une même échelle, de A1 à C2. */
export function SkillScale({ levels }: { levels: SkillLevels }) {
  return (
    <div>
      <div aria-hidden className="mb-2 hidden grid-cols-[12rem_1fr_5rem] gap-4 text-sm text-muted sm:grid">
        <span />
        <div className="grid grid-cols-6 text-center">
          {CEFR_LEVELS.map((level) => (
            <span key={level}>{level}</span>
          ))}
        </div>
        <span />
      </div>
      <ul className="space-y-4 sm:space-y-3">
        {SKILLS.map(({ value, label }) => {
          const level = levels[value];
          const reached = level ? CEFR_LEVELS.indexOf(level) : -1;
          return (
            <li
              key={value}
              className="grid grid-cols-[1fr_auto] items-center gap-x-4 gap-y-1.5 sm:grid-cols-[12rem_1fr_5rem]"
            >
              <span>{label}</span>
              <div aria-hidden className="col-span-2 row-start-2 grid grid-cols-6 gap-1 sm:col-span-1 sm:row-start-auto">
                {CEFR_LEVELS.map((step, index) => (
                  <span
                    key={step}
                    className={cn(
                      "h-3 first:rounded-l-full last:rounded-r-full",
                      index <= reached ? (index === reached ? "bg-accent" : "bg-primary") : "bg-sunken",
                    )}
                  />
                ))}
              </div>
              <span className={cn("text-right", level ? "font-semibold" : "text-base text-muted")}>
                {level ?? "À évaluer"}
              </span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
