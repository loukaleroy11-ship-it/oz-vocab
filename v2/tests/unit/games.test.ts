import { describe, expect, it } from "vitest";
import { buildGaps, buildLesson, buildPairs, selectPool } from "@/modules/games/domain";
import { word } from "./game-words";

const words = Array.from({ length: 60 }, (_, place) => word(place, { isFollowed: place < 5 }));
const like = word(100, { lemma: "like", translation: "aimer", alternatives: ["apprécier"] });
const love = word(101, { lemma: "love", translation: "adorer", alternatives: ["Aimer"] });

describe("les mots d'une partie", () => {
  it("commencent par ceux de l'utilisateur, puis suivent l'ordre d'apprentissage", () => {
    const pool = selectPool(words, 8, "a");
    expect(pool.slice(0, 5).every(({ isFollowed }) => isFollowed)).toBe(true);
    expect(pool.slice(5).map(({ lemma }) => lemma)).toEqual(["word5", "word6", "word7"]);
  });
});

describe("les paires", () => {
  it("n'utilisent un mot qu'une fois et gardent les mêmes mots des deux côtés", () => {
    const boards = buildPairs(words, "a", 3);
    expect(boards).toHaveLength(3);
    const all = boards.flatMap((board) => board.words.map(({ lemma }) => lemma));
    expect(new Set(all).size).toBe(15);
    for (const board of boards) expect(new Set(board.right)).toEqual(new Set(board.words));
  });

  it("ne mettent jamais ensemble deux mots de même sens", () => {
    for (let seed = 0; seed < 50; seed++) {
      for (const board of buildPairs([like, love, ...words.slice(0, 10)], String(seed), 2)) {
        expect(board.words.includes(like) && board.words.includes(love)).toBe(false);
      }
    }
  });
});

describe("le mot à trou", () => {
  it("écarte les mots sans phrase et propose la bonne réponse", () => {
    const rounds = buildGaps([word(200, { examples: [] }), ...words], words, "a", 61);
    expect(rounds).toHaveLength(60);
    for (const { word: item, gap, choices } of rounds) {
      expect(gap.word).toBe(item.lemma);
      expect(choices).toContain(item.lemma);
      expect(choices).toHaveLength(4);
    }
  });
});

describe("une leçon d'exercices", () => {
  const learned = (count: number) =>
    words.map((item, place) => ({
      ...item,
      reviewedAt: place < count ? new Date(Date.UTC(2026, 11, 28) - place * 86_400_000).toISOString() : null,
    }));
  const recent = ["word0", "word1", "word2", "word3", "word4", "word5", "word6", "word7", "word8", "word9"];

  it("mélange les trois exercices, dans un ordre qui change", () => {
    const orders = Array.from({ length: 10 }, (_, seed) => buildLesson(learned(30), String(seed)).map(({ kind }) => kind));
    for (const order of orders) expect(order.toSorted().join()).toBe("gap,gap,gap,gap,guess,guess,guess,guess,pairs,pairs");
    expect(new Set(orders.map((order) => order.join())).size).toBeGreaterThan(5);
  });

  it("n'emploie que des mots appris, dont une bonne part parmi les derniers", () => {
    for (let seed = 0; seed < 20; seed++) {
      const lesson = buildLesson(learned(30), String(seed));
      const used = new Set(lesson.flatMap((step) => (step.kind === "pairs" ? step.board.words : [step.word])));
      expect([...used].every(({ reviewedAt }) => reviewedAt !== null)).toBe(true);
      expect(used.size).toBeGreaterThanOrEqual(10);
      expect([...used].filter(({ lemma }) => recent.includes(lemma)).length).toBeGreaterThanOrEqual(4);
    }
  });

  it("reste possible avec un seul mot, et vide sans mot", () => {
    expect(buildLesson(learned(1), "a").map(({ kind }) => kind).toSorted()).toEqual(["gap", "guess"]);
    expect(buildLesson(words, "a")).toEqual([]);
  });
});
