import { describe, expect, it } from "vitest";
import { GOALS } from "@/modules/goals/options";
import { goalsSchema } from "@/modules/goals/schema";
import { suggestGoals } from "@/modules/goals/suggest";
import { DAILY_MINUTES } from "@/modules/profile/options";

const minutesOf = (goals: ReturnType<typeof suggestGoals>) =>
  (goals.review_sessions ?? 0) * 5 +
  (goals.new_words ?? 0) / 2 +
  (goals.conversation_minutes ?? 0) +
  (goals.grammar_minutes ?? 0) +
  (goals.reading_minutes ?? 0);

describe("suggestGoals", () => {
  it.each(DAILY_MINUTES.map((option) => Number(option.value)))(
    "tient dans %i minutes, avec des valeurs proposées par le formulaire",
    (minutes) => {
      const goals = suggestGoals(minutes, 0);
      expect(minutesOf(goals)).toBeLessThanOrEqual(minutes);
      for (const { kind, choices } of GOALS) {
        expect(choices).toContain(goals[kind] ?? 0);
      }
    },
  );

  it("n'ajoute pas de mots quand les révisions s'accumulent", () => {
    expect(suggestGoals(60, 41).new_words).toBeUndefined();
    expect(suggestGoals(60, 40).new_words).toBe(20);
  });
});

describe("goalsSchema", () => {
  const valid = {
    dailyMinutes: "15",
    new_words: "10",
    review_sessions: "1",
    conversation_minutes: "0",
    reading_minutes: "0",
    grammar_minutes: "0",
  };

  it("retire les objectifs à zéro", () => {
    expect(goalsSchema.parse(valid)).toEqual({
      dailyMinutes: 15,
      targets: { new_words: 10, review_sessions: 1 },
    });
  });

  it("refuse une valeur absente ou hors liste", () => {
    expect(goalsSchema.safeParse({ ...valid, new_words: "500" }).success).toBe(false);
    expect(goalsSchema.safeParse({ ...valid, new_words: undefined }).success).toBe(false);
  });
});
