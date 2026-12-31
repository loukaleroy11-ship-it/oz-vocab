import { expect, it } from "vitest";
import type { CefrLevel, Skill } from "@/modules/dashboard/domain";
import { levelLabel, middleLevel, weakestSkill, type PlacementResult } from "@/modules/placement/domain";

const result = (skill: Skill, level: CefrLevel): PlacementResult => ({
  skill,
  level,
  confidence: 0.9,
  answered: 7,
  correct: 4,
  missedTopics: [],
});

it("retient le niveau du milieu", () => {
  const results = [result("vocabulary", "C1"), result("grammar", "A1"), result("reading", "B1")];
  expect(middleLevel(results)).toBe("B1");
  expect(weakestSkill(results)?.skill).toBe("grammar");
});

it("ne désigne pas de point faible quand tout est au même niveau", () => {
  expect(weakestSkill([result("vocabulary", "A2"), result("grammar", "A2")])).toBeNull();
});

it("n'annonce pas un C1 exact, faute de questions plus difficiles", () => {
  expect(levelLabel("C1")).toBe("C1 ou plus");
  expect(levelLabel("B2")).toBe("B2");
});
