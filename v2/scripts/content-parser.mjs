/** Découpe un fichier de contenu en blocs « # titre | option » suivis de lignes « clé: valeur ». */
export function parseBlocks(text, file) {
  const blocks = [];
  text.split("\n").forEach((raw, index) => {
    const line = raw.trim();
    if (!line) return;
    const where = `${file}:${index + 1}`;
    if (line.startsWith("# ")) {
      blocks.push({ where, header: line.slice(2).split("|").map((part) => part.trim()), sections: [[]] });
      return;
    }
    const block = blocks.at(-1);
    if (!block) throw new Error(`${where} : ligne avant le premier titre`);
    if (line === "--") {
      block.sections.push([]);
      return;
    }
    const match = /^([a-z]+): (.+)$/.exec(line);
    if (!match) throw new Error(`${where} : ligne illisible`);
    block.sections.at(-1).push({ key: match[1], value: match[2].trim(), where });
  });
  return blocks;
}

/** « anglais = français » */
export function splitPair({ value, where }) {
  const parts = value.split(" = ");
  if (parts.length !== 2) throw new Error(`${where} : attendu « anglais = français »`);
  return parts.map((part) => part.trim());
}

/**
 * Lit les lignes d'une section : clés uniques, obligatoires ou répétables.
 * @param {{ key: string, value: string, where: string }[]} section
 * @param {string} where
 * @param {{ required?: string[], optional?: string[], repeated?: string[] }} keys
 */
export function readSection(section, where, { required = [], optional = [], repeated = [] }) {
  const result = Object.fromEntries(repeated.map((key) => [key, []]));
  for (const line of section) {
    if (repeated.includes(line.key)) result[line.key].push(line);
    else if (![...required, ...optional].includes(line.key)) {
      throw new Error(`${line.where} : clé inconnue « ${line.key} »`);
    } else if (result[line.key]) throw new Error(`${line.where} : « ${line.key} » en double`);
    else result[line.key] = line.value;
  }
  for (const key of required) if (!result[key]) throw new Error(`${where} : « ${key} » manque`);
  return result;
}

const CONTRACTIONS = [
  [/\bcannot\b/gi, "can't"],
  [/\bwill not\b/gi, "won't"],
  [/\b(do|does|did|is|are|was|were|have|has|had|would|should|could|must) not\b/gi, "$1n't"],
  [/\b(I) am\b/gi, "$1'm"],
  [/\b(you|we|they) are\b/gi, "$1're"],
  [/\b(I|you|we|they) have\b/gi, "$1've"],
  [/\b(I|you|he|she|it|we|they) will\b/gi, "$1'll"],
  [/\bcan't\b/gi, "cannot"],
  [/\bwon't\b/gi, "will not"],
  [/\b(do|does|did|is|are|was|were|have|has|had|would|should|could|must)n't\b/gi, "$1 not"],
  [/\b(I)'m\b/gi, "$1 am"],
  [/\b(you|we|they)'re\b/gi, "$1 are"],
  [/\b(I|you|we|they)'ve\b/gi, "$1 have"],
  [/\b(I|you|he|she|it|we|they)'ll\b/gi, "$1 will"],
];

/**
 * Accepte la forme contractée et la forme complète d'une même réponse.
 * @param {string[]} answers
 */
export function withContractions(answers) {
  const all = new Set(answers);
  for (const answer of all) for (const [from, to] of CONTRACTIONS) all.add(answer.replace(/** @type {RegExp} */ (from), /** @type {string} */ (to)));
  return [...all];
}
