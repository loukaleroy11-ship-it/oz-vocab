import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { describe, expect, it } from "vitest";
import recorded from "@/modules/vocabulary/recorded.json";
import { recordingKey } from "@/modules/vocabulary/recording-key.mjs";

const texts: Record<string, { text: string }> = JSON.parse(readFileSync("content/recordings.json", "utf8"));

describe("enregistrements", () => {
  it("retrouve le fichier d'un texte à partir du texte", () => {
    for (const [key, { text }] of Object.entries(texts)) expect(recordingKey(text)).toBe(key);
    expect(recorded.toSorted()).toEqual(Object.keys(texts).toSorted());
  });

  it.each(["en-GB", "en-US"])("a un fichier audio pour chaque texte, sans fichier inutile (%s)", (accent) => {
    const missing = Object.entries(texts)
      .filter(([key]) => !existsSync(`public/audio/${accent}/${key}.mp3`) || statSync(`public/audio/${accent}/${key}.mp3`).size < 2000)
      .map(([, { text }]) => text);
    expect(missing).toEqual([]);
    expect(readdirSync(`public/audio/${accent}`)).toHaveLength(Object.keys(texts).length);
  });
});
