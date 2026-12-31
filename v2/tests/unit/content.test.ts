import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { expect, it } from "vitest";
import { parseBlocks, readSection } from "../../scripts/content-parser.mjs";
import { fromBritfone, fromCmudict } from "../../scripts/ipa.mjs";

it("place l'accent tonique au début de la syllabe", () => {
  expect(fromBritfone("ɪ k s p ˈɪə ɹ ɪə n s")).toBe("ɪkˈspɪərɪəns");
  expect(fromCmudict("W AO1 T ER0")).toBe("ˈwɔːtər");
  expect(fromCmudict("G OW1")).toBe("ɡoʊ");
});

it("refuse une fiche mal écrite, en disant où", () => {
  expect(() => parseBlocks("fr: sans titre", "a.txt")).toThrow("a.txt:1");
  const [block] = parseBlocks("# go | verb\nfr: aller\nzz: ?", "a.txt");
  expect(() => readSection(block.sections[0], block.where, { required: ["fr"] })).toThrow("a.txt:3");
  expect(() => readSection([], "a.txt:1", { required: ["fr"] })).toThrow("« fr » manque");
});

it("garde seed.sql et les traductions à jour avec content/", () => {
  const translations = "src/modules/grammar/order-translations.json";
  const before = readFileSync("supabase/seed.sql", "utf8");
  const translated = readFileSync(translations, "utf8");
  execFileSync("node", ["scripts/build-content.mjs"]);
  expect(readFileSync(translations, "utf8") === translated, "lancer npm run content:build").toBe(true);
  expect(readFileSync("supabase/seed.sql", "utf8") === before, "lancer npm run content:build").toBe(true);
});
