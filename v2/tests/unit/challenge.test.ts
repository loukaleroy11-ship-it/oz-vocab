import { describe, expect, it } from "vitest";
import { addScore, buildChallenge, parseScores, rightChoice } from "@/modules/challenge/domain";
import { formatClock } from "@/modules/play/countdown";
import { word } from "./game-words";

const words = Array.from({ length: 60 }, (_, place) => word(place));

describe("le défi du jour", () => {
  it("est le même toute la journée et change le lendemain", () => {
    expect(buildChallenge(words, "2026-12-25")).toEqual(buildChallenge(words, "2026-12-25"));
    expect(buildChallenge(words, "2026-12-25")).not.toEqual(buildChallenge(words, "2026-12-26"));
  });

  it("propose quatre choix différents, dont la bonne réponse, dans les deux sens", () => {
    const questions = buildChallenge(words, "2026-12-25");
    expect(questions).toHaveLength(120);
    for (const question of questions) {
      expect(new Set(question.choices).size).toBe(4);
      expect(question.choices).toContain(rightChoice(question));
    }
    expect(new Set(questions.map(({ from }) => from))).toEqual(new Set(["en", "fr"]));
  });

  it("prend d'abord les mots de l'utilisateur", () => {
    const list = words.map((item, place) => ({ ...item, isFollowed: place >= 55 }));
    const asked = new Set(buildChallenge(list, "2026-12-25").map(({ word_id }) => word_id));
    for (const place of [55, 56, 57, 58, 59]) expect(asked).toContain(`id-${place}`);
    expect(asked.size).toBe(40);
  });

  it("ne propose jamais deux mots qui ont une traduction commune", () => {
    const list = [
      word(0, { lemma: "like", translation: "aimer", alternatives: ["apprécier"] }),
      word(1, { lemma: "love", translation: "adorer", alternatives: ["Aimer"] }),
      ...words.slice(2, 8),
    ];
    for (const { choices } of buildChallenge(list, "2026-12-25")) {
      expect(choices.includes("like") && choices.includes("love")).toBe(false);
      expect(choices.includes("aimer") && choices.includes("adorer")).toBe(false);
    }
  });

  it("s'arrête quand il n'y a pas assez de mots", () => {
    expect(buildChallenge(words.slice(0, 3), "2026-12-25")).toEqual([]);
  });
});

describe("les scores", () => {
  it("gardent le meilleur du jour et le record", () => {
    const first = addScore(null, "2026-12-25", 12);
    expect(first).toEqual({ day: "2026-12-25", best: 12, record: 12 });
    expect(addScore(first, "2026-12-25", 8)).toEqual(first);
    expect(addScore(first, "2026-12-26", 8)).toEqual({ day: "2026-12-26", best: 8, record: 12 });
  });

  it("ignorent un contenu abîmé", () => {
    expect(parseScores(null)).toBeNull();
    expect(parseScores("{")).toBeNull();
    expect(parseScores('{"day":1}')).toBeNull();
    expect(parseScores('{"day":"2026-12-25","best":3,"record":4}')).toEqual({ day: "2026-12-25", best: 3, record: 4 });
  });

  it("affichent le chrono en minutes et secondes", () => {
    expect([120, 61, 9].map(formatClock)).toEqual(["2:00", "1:01", "0:09"]);
  });
});
