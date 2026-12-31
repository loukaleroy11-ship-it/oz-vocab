// Convertit les dictionnaires de prononciation en API, avec l'accent tonique
// placé au début de la syllabe accentuée.

const BRITISH = { ɐ: "ʌ", ɛ: "e", ɛə: "eə", ɹ: "r" };

const AMERICAN = {
  AA: "ɑː", AE: "æ", AH: "ʌ", AO: "ɔː", AW: "aʊ", AY: "aɪ", EH: "e", ER: "ɜːr", EY: "eɪ",
  IH: "ɪ", IY: "iː", OW: "oʊ", OY: "ɔɪ", UH: "ʊ", UW: "uː",
  B: "b", CH: "tʃ", D: "d", DH: "ð", F: "f", G: "ɡ", HH: "h", JH: "dʒ", K: "k", L: "l", M: "m",
  N: "n", NG: "ŋ", P: "p", R: "r", S: "s", SH: "ʃ", T: "t", TH: "θ", V: "v", W: "w", Y: "j",
  Z: "z", ZH: "ʒ",
};
const AMERICAN_UNSTRESSED = { AH: "ə", ER: "ər", IY: "i" };

const VOWEL = /^[aeiouæɑɒɔəɜɪʊʌ]/;

/** Groupes de consonnes qui peuvent commencer une syllabe anglaise. */
const ONSETS = new Set(
  (
    "p b t d k ɡ f v θ ð s z ʃ ʒ h tʃ dʒ m n l r w j " +
    "pl pr pj bl br bj tr tw tj dr dw dj kl kr kw kj ɡl ɡr ɡw fl fr fj vj θr θw ʃr hj mj nj " +
    "sp st sk sf sm sn sl sw spl spr spj str stj skr skw skj"
  ).split(" "),
);

function join(phones) {
  const vowels = phones.flatMap((phone, index) => (VOWEL.test(phone.symbol) ? [index] : []));
  if (vowels.length < 2) return phones.map((phone) => phone.symbol).join("");

  const marks = new Map();
  vowels.forEach((vowel, order) => {
    if (!phones[vowel].stress) return;
    const previous = order === 0 ? -1 : vowels[order - 1];
    let start = order === 0 ? 0 : vowel;
    while (
      start - 1 > previous &&
      ONSETS.has(phones.slice(start - 1, vowel).map((phone) => phone.symbol).join(""))
    ) {
      start -= 1;
    }
    marks.set(start, phones[vowel].stress);
  });
  return phones.map((phone, index) => (marks.get(index) ?? "") + phone.symbol).join("");
}

/** Britfone : « m ˈʌ n iː », l'accent précède la voyelle. */
export function fromBritfone(text) {
  return join(
    text.trim().split(/\s+/).map((raw) => {
      const stress = /^[ˈˌ]/.exec(raw)?.[0] ?? "";
      const symbol = raw.slice(stress.length).replace("g", "ɡ");
      return { symbol: BRITISH[symbol] ?? symbol, stress };
    }),
  );
}

/** CMUdict : « M AH1 N IY0 », l'accent est un chiffre après la voyelle. */
export function fromCmudict(text) {
  return join(
    text.trim().split(/\s+/).map((raw) => {
      const [, code, digit] = /^([A-Z]+)(\d?)$/.exec(raw);
      const symbol = (digit === "0" && AMERICAN_UNSTRESSED[code]) || AMERICAN[code];
      return { symbol, stress: { 1: "ˈ", 2: "ˌ" }[digit] ?? "" };
    }),
  );
}
