export type WrittenWord = { text: string; isExpected: boolean };

const CONTRACTIONS: Array<[RegExp, string]> = [
  [/^can(?:'t|not)$/, "can not"],
  [/^won't$/, "will not"],
  [/^let's$/, "let us"],
  [/n't$/, " not"],
  [/'m$/, " am"],
  [/'re$/, " are"],
  [/'ve$/, " have"],
  [/'ll$/, " will"],
  [/^(it|he|she|that|what|where|there|here|who|how)'s$/, "$1 is"],
];

/** Un mot sans majuscule ni ponctuation, en forme longue : « Don't » et « do not » se valent. */
function wordKey(text: string) {
  const plain = text
    .toLowerCase()
    .replace(/[’‘`´]/g, "'")
    .replace(/[^\p{L}\p{N}'-]/gu, "")
    .replace(/^['-]+|['-]+$/g, "");
  const rule = CONTRACTIONS.find(([pattern]) => pattern.test(plain));
  return rule ? plain.replace(...rule) : plain;
}

const split = (text: string) =>
  text
    .trim()
    .split(/\s+/)
    .map((word) => ({ text: word, key: wordKey(word) }))
    .filter(({ key }) => key !== "");

/**
 * Compare une phrase écrite au modèle. « isSame » est sûr ; une différence ne prouve pas une faute,
 * car une phrase se traduit souvent de plusieurs façons.
 */
export function compareWriting(written: string, model: string): { isSame: boolean; words: WrittenWord[] } {
  const mine = split(written);
  const expected = split(model);
  const join = (words: Array<{ key: string }>) => words.map(({ key }) => key).join(" ");

  // Plus longue suite de mots communs, dans l'ordre.
  const common = Array.from({ length: mine.length + 1 }, () => new Array<number>(expected.length + 1).fill(0));
  for (let i = mine.length - 1; i >= 0; i--) {
    for (let j = expected.length - 1; j >= 0; j--) {
      common[i][j] =
        mine[i].key === expected[j].key ? common[i + 1][j + 1] + 1 : Math.max(common[i + 1][j], common[i][j + 1]);
    }
  }
  let place = 0;
  const words = mine.map(({ text, key }, i) => {
    while (place < expected.length && expected[place].key !== key && common[i][place + 1] === common[i][place]) place++;
    const isExpected = place < expected.length && expected[place].key === key;
    if (isExpected) place++;
    return { text, isExpected };
  });
  return { isSame: join(mine) === join(expected), words };
}
