import { describe, expect, it } from "vitest";
import { BADGES, longestStreak, nextBadge, rateBadges, type Progress } from "@/modules/badges/domain";

const none: Progress = {
  hasLevel: false,
  learnedWords: 0,
  rightAnswers: 0,
  bestStreak: 0,
  finishedLessons: 0,
  studyMinutes: 0,
};
const earned = (progress: Partial<Progress>) =>
  rateBadges({ ...none, ...progress }).flatMap(({ isEarned, code }) => (isEarned ? [code] : []));

describe("les badges", () => {
  it("ne se gagnent qu'avec de vrais résultats", () => {
    expect(earned({})).toEqual([]);
    expect(earned({ learnedWords: 9 })).toEqual([]);
    expect(earned({ hasLevel: true, learnedWords: 10 })).toEqual(["level", "words-10"]);
    expect(earned({ bestStreak: 8 })).toEqual(["streak-3", "streak-7"]);
  });

  it("ont chacun un code unique, et un avancement qui ne dépasse pas l'objectif", () => {
    expect(new Set(BADGES.map(({ code }) => code)).size).toBe(BADGES.length);
    for (const { done, target } of rateBadges({ ...none, learnedWords: 5000 })) expect(done).toBeLessThanOrEqual(target);
  });

  it("annoncent le plus proche parmi ceux commencés", () => {
    expect(nextBadge(rateBadges(none))).toBeUndefined();
    expect(nextBadge(rateBadges({ ...none, learnedWords: 12, bestStreak: 2 }))?.code).toBe("streak-3");
  });
});

it("trouve la plus longue suite de jours, même passée et à cheval sur deux mois", () => {
  expect(longestStreak([])).toBe(0);
  expect(longestStreak(["2026-12-01"])).toBe(1);
  expect(longestStreak(["2026-11-29", "2026-11-30", "2026-12-01", "2026-12-05", "2026-12-06"])).toBe(3);
});
