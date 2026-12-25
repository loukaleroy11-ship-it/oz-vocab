import { describe, expect, it } from "vitest";
import {
  addDays,
  formatDuration,
  goalProgress,
  lastSevenDays,
  overallLevel,
  type DayActivity,
} from "@/modules/dashboard/domain";

const activity = (values: Partial<DayActivity>): DayActivity => ({
  day: "2026-12-23",
  study_seconds: 0,
  new_words: 0,
  review_sessions: 0,
  conversation_seconds: 0,
  reading_seconds: 0,
  grammar_seconds: 0,
  ...values,
});

describe("tableau de bord", () => {
  it("compte l'avancement du jour en minutes entières", () => {
    const [words, talk] = goalProgress(
      { new_words: 10, conversation_minutes: 10 },
      activity({ new_words: 4, conversation_seconds: 359 }),
    );
    expect(words).toMatchObject({ done: 4, target: 10 });
    expect(talk).toMatchObject({ done: 5, target: 10 });
  });

  it("affiche zéro sans activité", () => {
    expect(goalProgress({ new_words: 10 }, undefined)[0].done).toBe(0);
  });

  it("passe les changements de mois et d'année", () => {
    expect(addDays("2027-01-01", -1)).toBe("2026-12-31");
  });

  it("complète les jours sans activité", () => {
    const days = lastSevenDays("2026-12-23", [activity({ day: "2026-12-20", study_seconds: 600 })]);
    expect(days.map((day) => day.minutes)).toEqual([0, 0, 0, 10, 0, 0, 0]);
  });

  it("n'annonce un niveau général qu'avec les six compétences", () => {
    const levels = { vocabulary: "A2", grammar: "A2", listening: "A2", reading: "B1", speaking: "A1" } as const;
    expect(overallLevel(levels)).toBeNull();
    expect(overallLevel({ ...levels, writing: "A1" })).toBe("A2");
  });

  it("écrit les durées lisiblement", () => {
    expect([0, 1500, 3600, 7320].map(formatDuration)).toEqual(["0 min", "25 min", "1 h", "2 h 02"]);
  });
});
