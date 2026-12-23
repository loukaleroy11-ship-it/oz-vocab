import { expect, it } from "vitest";
import { isMastered, suggestLesson, type LessonProgress } from "@/modules/grammar/domain";
import { withContractions } from "../../scripts/content-parser.mjs";

const lesson = (slug: string, cefr_level: LessonProgress["cefr_level"], attempted = 0, correct = 0): LessonProgress => ({
  slug, title_fr: slug, title_en: slug, cefr_level, section: "tenses", exercises: 10, attempted, correct,
});

it("considère une leçon acquise à partir de 80 % de réussite", () => {
  expect([7, 8, 10].map((correct) => isMastered({ exercises: 10, correct }))).toEqual([false, true, true]);
  expect(isMastered({ exercises: 0, correct: 0 })).toBe(false);
});

it("conseille la leçon commencée, puis celle du niveau de l'utilisateur", () => {
  const [a, b, c] = [lesson("a", "A1"), lesson("b", "A2"), lesson("c", "B1")];
  const slug = (...args: Parameters<typeof suggestLesson>) => suggestLesson(...args)?.slug;
  expect(slug([a, b, c], undefined)).toBe("a");
  expect(slug([a, b, c], "A2")).toBe("b");
  expect(slug([a, b, c], "C1")).toBe("a");
  expect(slug([a, b, lesson("c", "B1", 4, 2)], "A1")).toBe("c");
  expect(slug([lesson("a", "A1", 10, 9)], "A1")).toBeUndefined();
});

it("accepte les formes contractées et complètes", () => {
  expect(withContractions(["isn't listening"])).toContain("is not listening");
  expect(withContractions(["won't forget"])).toContain("will not forget");
  expect(withContractions(["she will not go"])).toEqual(expect.arrayContaining(["she won't go", "she'll not go"]));
  expect(withContractions(["went"])).toEqual(["went"]);
});
