// Construit supabase/seed.sql à partir de content/.
// Usage : npm run content:build
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { recordingKey } from "../src/modules/vocabulary/recording-key.mjs";
import { parseBlocks, readSection, splitPair, withContractions } from "./content-parser.mjs";
import { fromBritfone, fromCmudict } from "./ipa.mjs";

const root = fileURLToPath(new URL("..", import.meta.url));
const read = (path) => readFileSync(`${root}content/${path}`, "utf8");
const lines = (path) => read(path).split(/\r?\n/).filter(Boolean);

const LEVELS = ["A1", "A2", "B1", "B2", "C1", "C2"];
const REGISTERS = ["neutral", "informal", "formal", "professional"];
const ACCENTS = ["en-GB", "en-US", "en-AU"];
const CLASSES = [
  "verb", "noun", "adjective", "adverb", "preposition", "pronoun", "determiner",
  "conjunction", "interjection", "number", "other",
];

const SOURCES = [
  {
    key: "wordfreq", name: "wordfreq", version: "3.1.1",
    url: "https://github.com/rspeer/wordfreq", license: "CC BY-SA 4.0",
    description: "Fréquence générale : Wikipédia, sous-titres (dont SUBTLEX), presse, livres et web.",
  },
  {
    key: "ngsl-spoken", name: "NGSL-Spoken", version: "1.2",
    url: "https://www.newgeneralservicelist.com/ngsl-spoken", license: "CC BY-SA 4.0",
    description: "Fréquence dans l'anglais parlé. Browne, C., Culligan, B. (2013).",
  },
  {
    key: "cefr-j", name: "CEFR-J Wordlist", version: "1.5",
    url: "https://github.com/openlanguageprofiles/olp-en-cefrj", license: "Usage libre avec citation",
    description: "Niveaux A1 à B2. Yukio Tono, Tokyo University of Foreign Studies.",
  },
  {
    key: "octanove", name: "Octanove Vocabulary Profile", version: "1.0",
    url: "https://github.com/openlanguageprofiles/olp-en-cefrj", license: "CC BY-SA 4.0",
    description: "Niveaux C1 et C2. Octanove Labs.",
  },
  {
    key: "britfone", name: "Britfone", version: "3.0.1",
    url: "https://github.com/JoseLlarena/Britfone", license: "MIT",
    description: "Prononciation britannique.",
  },
  {
    key: "cmudict", name: "CMUdict", version: "0.7b",
    url: "https://github.com/cmusphinx/cmudict", license: "BSD",
    description: "Prononciation américaine. Carnegie Mellon University.",
  },
  {
    key: "redaction", name: "Rédaction Oz Vocab", version: "1",
    url: null, license: "Oz Vocab",
    description: "Textes rédigés avec l'aide d'une IA, pas encore relus par un enseignant.",
  },
];

const CATEGORIES = [
  { slug: "connecteurs-logiques", label_fr: "Connecteurs logiques", position: 1 },
  { slug: "verbes-irreguliers", label_fr: "Verbes irréguliers", position: 2 },
];

// Sources ---------------------------------------------------------------------

const frequency = new Map(
  lines("sources/wordfreq-en-3.1.1.tsv").slice(1).map((line) => {
    const [word, rank, zipf] = line.split("\t");
    // Échelle de Zipf : 3 correspond à une occurrence par million de mots.
    return [word, { rank: Number(rank), perMillion: Number((10 ** (Number(zipf) - 3)).toFixed(2)) }];
  }),
);

const spokenFrequency = new Map(
  lines("sources/ngsls_stats.csv").slice(1).map((line) => {
    const [word, rank, , perMillion] = line.split(",");
    return [word.toLowerCase(), { rank: Number(rank), perMillion: Number(perMillion) }];
  }),
);

const SOURCE_CLASSES = {
  "be-verb": "verb", "do-verb": "verb", "have-verb": "verb", "modal auxiliary": "verb",
};
const levels = new Map();
for (const [file, source] of [
  ["sources/cefrj-vocabulary-profile-1.5.csv", "cefr-j"],
  ["sources/octanove-vocabulary-profile-c1c2-1.0.csv", "octanove"],
]) {
  for (const line of lines(file).slice(1)) {
    const [headwords, rawClass, level] = line.split(",");
    if (!LEVELS.includes(level)) continue;
    for (const word of headwords.split("/")) {
      const key = `${word.trim().toLowerCase()}|${SOURCE_CLASSES[rawClass] ?? rawClass}`;
      const known = levels.get(key);
      if (!known || LEVELS.indexOf(level) < LEVELS.indexOf(known.level)) levels.set(key, { level, source });
    }
  }
}

/** Articles : leur forme réduite est la forme normale. */
const REDUCED = new Set(["the", "a"]);
/** Une forme pleine est plus longue, ou de même longueur sans la voyelle neutre seule. */
const fullness = (ipa) => ipa.length * 2 - (/(?<![ɪeʊ])ə(?!ʊ)/.test(ipa) ? 1 : 0);

/** `isReduced` dit si la première prononciation d'un petit mot est trop faible pour être montrée. */
function readDictionary(file, separator, convert, isReduced) {
  const entries = new Map();
  for (const line of lines(file)) {
    const index = line.indexOf(separator);
    const word = line.slice(0, index).replace(/\(\d+\)$/, "").toLowerCase();
    entries.set(word, [...(entries.get(word) ?? []), line.slice(index + separator.length)]);
  }
  /** `variant` : numéro de la prononciation voulue, quand un mot en a plusieurs selon le sens (close, live). */
  return (text, variant) => {
    const words = text.toLowerCase().replace(/[^a-z' ]/g, "").split(" ");
    const parts = words.map((word) => {
      const variants = entries.get(word)?.map(convert);
      if (!variants) return null;
      if (variant) return variants[variant - 1] ?? null;
      if (REDUCED.has(word)) return variants[0];
      // Autres petits mots grammaticaux : on montre la forme pleine (« biː », pas « bɪ »).
      const isShort = !variants.some((variant) => /[ˈˌ]/.test(variant));
      return isShort && isReduced(variants[0]) ? variants.reduce((best, item) => (fullness(item) > fullness(best) ? item : best)) : variants[0];
    });
    return parts.includes(null) ? null : parts.join(" ");
  };
}
const british = readDictionary("sources/britfone.main.3.0.1.csv", ", ", fromBritfone, () => true);
const american = readDictionary("sources/cmudict-top20k.dict", " ", fromCmudict, (ipa) => ipa.includes("ə"));

// Mots ------------------------------------------------------------------------

function buildWord({ where, header, sections }) {
  const [lemma, wordClass, ...options] = header;
  if (!CLASSES.includes(wordClass)) throw new Error(`${where} : nature inconnue « ${wordClass} »`);
  const chosenLevel = options.find((option) => LEVELS.includes(option));
  const unknown = options.filter(
    (option) => option !== chosenLevel && !["irregular", "connector", "phrasal", "expression"].includes(option),
  );
  if (unknown.length) throw new Error(`${where} : option inconnue « ${unknown} »`);

  const kind = options.includes("phrasal") ? "phrasal_verb" : options.includes("expression") ? "expression" : "word";
  const sourced = levels.get(`${lemma.toLowerCase()}|${wordClass}`);
  if (kind === "word" && chosenLevel) throw new Error(`${where} : le niveau d'un mot vient des sources`);
  const level = kind === "word" ? sourced : chosenLevel && { level: chosenLevel, source: "redaction" };
  if (!level) throw new Error(`${where} : aucun niveau pour « ${lemma} » (${wordClass})`);

  const senses = sections.map((section) =>
    readSection(section, where, {
      required: ["fr", "def", "exp", "use"],
      optional: ["gram", "err", "register", "region", "us", "say"],
      repeated: ["ex", "col", "syn", "ant"],
    }),
  );
  const { register = "neutral", us, region, say = "" } = senses[0];
  const [sayBritish, sayAmerican] = say.split(",").map(Number);
  if (!REGISTERS.includes(register)) throw new Error(`${where} : registre inconnu`);
  const regions = region ? region.split(",").map((accent) => accent.trim()) : [];
  if (regions.some((accent) => !ACCENTS.includes(accent))) throw new Error(`${where} : région inconnue`);

  const pronunciations = [
    { accent: "en-GB", ipa: british(lemma, sayBritish), spelling: null, source: "britfone" },
    { accent: "en-US", ipa: american(us ?? lemma, sayAmerican), spelling: us ?? null, source: "cmudict" },
  ].filter((item) => item.ipa);
  if (pronunciations.length < 2) throw new Error(`${where} : prononciation introuvable pour « ${lemma} »`);

  // Deux orthographes (colour, color) : on retient la plus fréquente.
  const general =
    kind === "word"
      ? [lemma, us]
          .flatMap((spelling) => frequency.get(spelling?.toLowerCase()) ?? [])
          .sort((a, b) => a.rank - b.rank)[0]
      : undefined;
  if (kind === "word" && !general) throw new Error(`${where} : fréquence introuvable pour « ${lemma} »`);
  const spoken = kind === "word" ? spokenFrequency.get((us ?? lemma).toLowerCase()) : undefined;

  return {
    lemma, class: wordClass, kind, register,
    level: level.level,
    level_source: level.source,
    categories: [
      ...(options.includes("connector") ? ["connecteurs-logiques"] : []),
      ...(options.includes("irregular") ? ["verbes-irreguliers"] : []),
    ],
    pronunciations,
    frequencies: [
      ...(general ? [{ source: "wordfreq", rank: general.rank, per_million: general.perMillion }] : []),
      ...(spoken ? [{ source: "ngsl-spoken", rank: spoken.rank, per_million: spoken.perMillion }] : []),
    ],
    senses: senses.map((sense) => {
      const [translation, ...alternatives] = sense.fr.split(" ; ");
      if (!sense.ex.length || !sense.col.length) throw new Error(`${where} : exemple ou association manquante`);
      const pairs = (key, kindName) =>
        sense[key].map(splitPair).map(([en, fr]) => ({ kind: kindName, en, fr }));
      return {
        translation, alternatives, definition: sense.def, explanation: sense.exp, usage: sense.use,
        grammar: sense.gram ?? null, mistakes: sense.err ?? null, regions,
        examples: sense.ex.map(splitPair).map(([en, fr]) => ({ en, fr })),
        associations: [...pairs("col", "collocation"), ...pairs("syn", "synonym"), ...pairs("ant", "antonym")],
      };
    }),
  };
}

const parseFolder = (folder) =>
  readdirSync(`${root}content/${folder}`)
    .filter((file) => file.endsWith(".txt"))
    .sort()
    .flatMap((file) => parseBlocks(read(`${folder}/${file}`), `${folder}/${file}`));

const words = parseFolder("vocabulary").map(buildWord);
const seen = new Set();
for (const word of words) {
  const key = `${word.lemma.toLowerCase()}|${word.class}`;
  if (seen.has(key)) throw new Error(`Doublon : ${key}`);
  seen.add(key);
}

// Ordre d'apprentissage : le niveau d'abord, puis la fréquence. Les expressions,
// sans fréquence mesurée, viennent à la fin de leur niveau.
const rankOf = (word) => word.frequencies[0]?.rank ?? Infinity;
words.sort(
  (a, b) =>
    LEVELS.indexOf(a.level) - LEVELS.indexOf(b.level) ||
    (rankOf(a) === rankOf(b) ? 0 : rankOf(a) - rankOf(b)),
);
words.forEach((word, index) => (word.learning_rank = index + 1));

// Test de niveau ----------------------------------------------------------------

const PLACEMENT_SKILLS = ["vocabulary", "grammar", "reading"];

/** Identifiant stable : modifier une question garde les réponses déjà enregistrées. */
function stableId(text) {
  const hex = createHash("sha256").update(text).digest("hex");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-8${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

function buildQuestion({ where, header, sections }) {
  const [code, skill, level, topic] = header;
  if (!PLACEMENT_SKILLS.includes(skill) || !LEVELS.includes(level) || !topic || sections.length !== 1) {
    throw new Error(`${where} : question mal formée`);
  }
  const fields = readSection(sections[0], where, { required: ["ask", "q"], optional: ["text"], repeated: ["a"] });
  const answers = fields.a.map(({ value }) => value);
  if (answers.length !== 4 || new Set(answers).size !== 4) throw new Error(`${where} : il faut 4 réponses différentes`);
  const order = [0, 1, 2, 3].sort((a, b) => (stableId(`${code}${a}`) < stableId(`${code}${b}`) ? -1 : 1));
  return {
    id: stableId(`placement|${code}`), skill, level,
    prompt: { topic, instruction: fields.ask, text: fields.text ?? null, question: fields.q, options: order.map((i) => answers[i]) },
    correct: order.indexOf(0),
  };
}

const questions = parseFolder("placement").map(buildQuestion);
if (new Set(questions.map(({ id }) => id)).size !== questions.length) throw new Error("Code de question en double");

// Grammaire ----------------------------------------------------------------------

const TOPICS = ["tense", "structure", "modal", "style"];
const GRAMMAR_FILES = [
  { file: "1-temps.txt", section: "tenses" },
  { file: "2-debutant.txt", section: "beginner" },
  { file: "3-intermediaire.txt", section: "intermediate" },
  { file: "4-avance.txt", section: "advanced" },
];

/** Sens de chaque phrase à remettre en ordre, affiché avant la réponse. */
const orderTranslations = {};

function buildExercise(section, where, slug, position) {
  const fields = readSection(section, where, { required: ["d", "ask", "why"], optional: ["q", "ok", "order", "fr"], repeated: ["a"] });
  const at = section[0].where;
  const difficulty = Number(fields.d);
  if (![1, 2, 3].includes(difficulty)) throw new Error(`${at} : difficulté inconnue`);
  const base = { position, difficulty, explanation: fields.why };
  const alternatives = fields.ok?.split(" ; ") ?? [];

  if (Boolean(fields.order) !== Boolean(fields.fr)) throw new Error(`${at} : « order » et « fr » vont ensemble`);
  if (fields.order) {
    const id = stableId(`grammar|${slug}|${fields.order}`);
    orderTranslations[id] = fields.fr;
    const sentence = fields.order.replace(/[.?!]$/, "");
    const words = sentence.replaceAll(",", "").split(" ");
    const shuffled = words
      .map((word, index) => ({ word, key: stableId(`${fields.order}|${index}`) }))
      .sort((a, b) => (a.key < b.key ? -1 : 1))
      .map(({ word }) => word);
    if (shuffled.join(" ") === words.join(" ")) shuffled.reverse();
    return {
      ...base, id, type: "order",
      prompt: { instruction: fields.ask, question: null, options: shuffled, end: fields.order.slice(sentence.length) },
      answers: [fields.order, ...alternatives],
    };
  }
  if (!fields.q) throw new Error(`${at} : question manquante`);
  const id = stableId(`grammar|${slug}|${fields.q}`);
  const options = fields.a.map(({ value }) => value);
  if (options.length) {
    if (fields.ok || options.length < 3 || new Set(options).size !== options.length) {
      throw new Error(`${at} : il faut au moins 3 réponses différentes`);
    }
    const shuffled = options.toSorted((a, b) => (stableId(`${id}${a}`) < stableId(`${id}${b}`) ? -1 : 1));
    return { ...base, id, type: "choice", prompt: { instruction: fields.ask, question: fields.q, options: shuffled }, answers: [options[0]] };
  }
  if (!alternatives.length) throw new Error(`${at} : réponse manquante`);
  return { ...base, id, type: "write", prompt: { instruction: fields.ask, question: fields.q, options: [] }, answers: withContractions(alternatives) };
}

function buildLesson({ where, header, sections: [lesson, ...exercises] }, section, position) {
  const [slug, topic, level, titleFr, titleEn] = header;
  if (!TOPICS.includes(topic) || !LEVELS.includes(level) || !titleEn) throw new Error(`${where} : leçon mal formée`);
  const fields = readSection(lesson, where, {
    required: ["fr", "en"], optional: ["time"], repeated: ["aff", "neg", "int", "use", "rule", "ex", "err"],
  });
  const pairs = (key) => fields[key].map(splitPair).map(([text, example]) => ({ text, example }));
  if (fields.ex.length < 2 || fields.err.length < 2 || exercises.length < 6) {
    throw new Error(`${where} : il faut 2 exemples, 2 erreurs et 6 exercices`);
  }
  return {
    slug, topic, level, title_fr: titleFr, title_en: titleEn, position,
    content: {
      section, explanation_fr: fields.fr, explanation_en: fields.en,
      affirmative: pairs("aff"), negative: pairs("neg"), question: pairs("int"),
      uses: pairs("use"), rules: pairs("rule"), markers: fields.time?.split(" ; ") ?? [],
      examples: fields.ex.map(splitPair).map(([en, fr]) => ({ en, fr })),
      mistakes: fields.err.map(({ value, where: at }) => {
        const [wrong, right, why, extra] = value.split(" = ");
        if (!why || extra) throw new Error(`${at} : attendu « faux = juste = explication »`);
        return { wrong, right, why };
      }),
    },
    exercises: exercises.map((exercise, index) => buildExercise(exercise, where, slug, index + 1)),
  };
}

const lessons = GRAMMAR_FILES.flatMap(({ file, section }, part) =>
  parseBlocks(read(`grammar/${file}`), `grammar/${file}`).map((block, index) =>
    buildLesson(block, section, part * 100 + index + 1),
  ),
);

const verbs = lines("grammar/irregular-verbs.tsv").slice(1).map((line, index) => {
  const [base, past, participle, fr] = line.split("\t");
  if (!fr) throw new Error(`irregular-verbs.tsv:${index + 2} : colonne manquante`);
  return {
    base, fr, past: past.split("/"), participle: participle.split("/"),
    level: levels.get(`${base}|verb`)?.level ?? null, position: index + 1,
  };
});

// Les exercices sur les verbes irréguliers découlent du tableau.
lessons.push({
  slug: "irregular-verbs", topic: "tense", level: "A2", position: 99,
  title_fr: "Les verbes irréguliers", title_en: "Irregular verbs",
  content: {
    section: "tenses",
    explanation_fr: `Le prétérit et le participe passé de ces ${verbs.length} verbes ne suivent pas la règle en -ed. Les premiers de la liste sont les plus utiles : apprends-les par petits groupes, à voix haute.`,
    explanation_en: "These verbs do not take -ed in the past. Learn the most useful ones first.",
    affirmative: [], negative: [], question: [], uses: [], rules: [], markers: [],
    examples: [
      { en: "I went home early.", fr: "Je suis rentré tôt." },
      { en: "She has written a book.", fr: "Elle a écrit un livre." },
    ],
    mistakes: [],
  },
  exercises: verbs.flatMap((verb, index) =>
    [["past", "Écris le prétérit."], ["participle", "Écris le participe passé."]].map(([form, instruction], offset) => ({
      id: stableId(`grammar|irregular-verbs|${verb.base}|${form}`), type: "write",
      position: index * 2 + offset + 1, difficulty: Math.min(3, 1 + Math.floor((index * 3) / verbs.length)),
      prompt: { instruction, question: `to ${verb.base} (${verb.fr.replace(/ \((.+)\)$/, ", $1")})`, options: [] },
      answers: verb[form],
      explanation: `${verb.base}, ${verb.past.join(" ou ")}, ${verb.participle.join(" ou ")}.`,
    })),
  ),
});

const exerciseIds = lessons.flatMap((lesson) => lesson.exercises.map(({ id }) => id));
if (new Set(exerciseIds).size !== exerciseIds.length) throw new Error("Exercice de grammaire en double");

// Sortie ------------------------------------------------------------------------

const TAG = "$contenu$";
const json = (value) => {
  const text = JSON.stringify(value);
  if (text.includes(TAG)) throw new Error("Contenu incompatible avec le format de sortie");
  return `${TAG}${text}${TAG}::jsonb`;
};
const list = (items) => `[\n${items.map((item) => JSON.stringify(item)).join(",\n")}\n]`;

writeFileSync(
  `${root}supabase/seed.sql`,
  `-- Fichier généré par « npm run content:build » à partir de content/. Ne pas modifier à la main.
select private.import_vocabulary(
  ${json(SOURCES)},
  ${json(CATEGORIES)},
  ${TAG}${list(words)}${TAG}::jsonb
);
select private.import_placement_questions(${TAG}${list(questions)}${TAG}::jsonb);
select private.import_grammar(
  ${TAG}${list(lessons)}${TAG}::jsonb,
  ${TAG}${list(verbs)}${TAG}::jsonb
);
`,
);

// Textes à enregistrer : tout ce qu'un bouton « Écouter » peut lire. Voir content/README.md.
const spoken = new Map();
const say = (text, ipa = {}) => spoken.set(recordingKey(text), { text, ...ipa });
for (const { examples } of [...words.flatMap(({ senses }) => senses), ...lessons.map(({ content }) => content)]) {
  examples.forEach(({ en }) => say(en));
}
for (const { base, past, participle } of verbs) say(`${base}, ${past[0]}, ${participle[0]}`);
for (const { lemma, pronunciations } of words) {
  say(lemma, Object.fromEntries(pronunciations.map(({ accent, ipa }) => [accent, ipa])));
}
const texts = new Set([...spoken.values()].map(({ text }) => text));
if (texts.size !== spoken.size) throw new Error("Deux textes à enregistrer ont le même nom de fichier");
writeFileSync(
  `${root}content/recordings.json`,
  `${JSON.stringify(Object.fromEntries([...spoken].sort(([a], [b]) => (a < b ? -1 : 1))), null, 1)}\n`,
);
writeFileSync(`${root}src/modules/vocabulary/recorded.json`, `${JSON.stringify([...spoken.keys()].sort())}\n`);

const count = (items, key) =>
  Object.entries(Object.groupBy(items, (item) => item[key])).map(([name, group]) => `${name} ${group.length}`).join(", ");
console.log(`${words.length} fiches : ${count(words, "level")}`);
console.log(`${questions.length} questions : ${count(questions, "level")}`);
console.log(`${lessons.length} leçons, ${exerciseIds.length} exercices, ${verbs.length} verbes irréguliers`);
console.log(`${spoken.size} textes à enregistrer (python scripts/record-audio.py)`);
// Dans le code plutôt que dans la base : les phrases déjà installées n'ont pas à être réécrites.
writeFileSync(
  `${root}src/modules/grammar/order-translations.json`,
  `${JSON.stringify(orderTranslations, null, 2)}\n`,
);
