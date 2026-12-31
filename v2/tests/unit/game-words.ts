import type { GameWord } from "@/modules/games/domain";

export const word = (place: number, changes: Partial<GameWord> = {}): GameWord => ({
  word_id: `id-${place}`,
  lemma: `word${place}`,
  kind: "word",
  word_class: place % 2 ? "verb" : "noun",
  translation: `mot${place}`,
  alternatives: [],
  definition: null,
  explanation: null,
  examples: [{ en: `This is word${place} here.`, fr: `Voici mot${place}.` }],
  pronunciations: [],
  isFollowed: false,
  isSetAside: false,
  reviewedAt: null,
  ...changes,
});
