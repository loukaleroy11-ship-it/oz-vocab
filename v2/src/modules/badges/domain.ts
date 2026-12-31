/** Cumuls lus dans la base. Aucun ne baisse avec le temps : un badge gagné ne se perd pas. */
export type Progress = {
  hasLevel: boolean;
  learnedWords: number;
  rightAnswers: number;
  bestStreak: number;
  finishedLessons: number;
  studyMinutes: number;
};

type Measure = (progress: Progress) => number;
const levelTest: Measure = ({ hasLevel }) => Number(hasLevel);
const learnedWords: Measure = (progress) => progress.learnedWords;
const rightAnswers: Measure = (progress) => progress.rightAnswers;
const bestStreak: Measure = (progress) => progress.bestStreak;
const finishedLessons: Measure = (progress) => progress.finishedLessons;
const studyMinutes: Measure = (progress) => progress.studyMinutes;

export const BADGES = [
  { code: "level", icon: "compass", title: "Point de départ", goal: "Passer le test de niveau", target: 1, measure: levelTest },
  { code: "words-10", icon: "sprout", title: "Premières graines", goal: "Apprendre 10 mots", target: 10, measure: learnedWords },
  { code: "words-50", icon: "sprout", title: "Jeune pousse", goal: "Apprendre 50 mots", target: 50, measure: learnedWords },
  { code: "words-200", icon: "sprout", title: "Jardin fleuri", goal: "Apprendre 200 mots", target: 200, measure: learnedWords },
  { code: "answers-50", icon: "target", title: "Dans le mille", goal: "Donner 50 bonnes réponses en révision", target: 50, measure: rightAnswers },
  { code: "answers-250", icon: "target", title: "Bonne mémoire", goal: "Donner 250 bonnes réponses en révision", target: 250, measure: rightAnswers },
  { code: "answers-1000", icon: "target", title: "Mémoire d'éléphant", goal: "Donner 1 000 bonnes réponses en révision", target: 1000, measure: rightAnswers },
  { code: "streak-3", icon: "flame", title: "C'est parti", goal: "Apprendre 3 jours de suite", target: 3, measure: bestStreak },
  { code: "streak-7", icon: "flame", title: "Une semaine entière", goal: "Apprendre 7 jours de suite", target: 7, measure: bestStreak },
  { code: "streak-30", icon: "flame", title: "Un mois sans pause", goal: "Apprendre 30 jours de suite", target: 30, measure: bestStreak },
  { code: "grammar-1", icon: "book", title: "Première règle", goal: "Faire tous les exercices d'une leçon de grammaire", target: 1, measure: finishedLessons },
  { code: "grammar-10", icon: "book", title: "Bonne grammaire", goal: "Faire tous les exercices de 10 leçons de grammaire", target: 10, measure: finishedLessons },
  { code: "time-60", icon: "clock", title: "Première heure", goal: "Étudier 1 heure en tout", target: 60, measure: studyMinutes },
  { code: "time-600", icon: "clock", title: "Dix heures", goal: "Étudier 10 heures en tout", target: 600, measure: studyMinutes },
] as const;

export type Badge = {
  code: string;
  icon: (typeof BADGES)[number]["icon"];
  title: string;
  goal: string;
  target: number;
  /** Avancement réel, plafonné à l'objectif. */
  done: number;
  isEarned: boolean;
};

export const rateBadges = (progress: Progress): Badge[] =>
  BADGES.map(({ measure, ...badge }) => {
    const done = Math.min(measure(progress), badge.target);
    return { ...badge, done, isEarned: done === badge.target };
  });

/** Le badge à gagner le plus avancé, parmi ceux déjà commencés. */
export const nextBadge = (badges: readonly Badge[]) =>
  badges
    .filter(({ isEarned, done }) => !isEarned && done > 0)
    .toSorted((a, b) => b.done / b.target - a.done / a.target)
    .at(0);

const DAY = 86_400_000;

/** Plus longue suite de jours d'étude. Les jours, au format AAAA-MM-JJ, arrivent dans l'ordre. */
export function longestStreak(days: readonly string[]) {
  let best = 0;
  let run = 0;
  let previous = Number.NaN;
  for (const day of days) {
    const date = Date.parse(day);
    run = date - previous === DAY ? run + 1 : 1;
    best = Math.max(best, run);
    previous = date;
  }
  return best;
}
