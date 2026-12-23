/** Sections dont le module n'est pas encore construit. À retirer au fil des phases. */
export const UPCOMING_SECTIONS = {
  vocabulary: {
    title: "Vocabulaire",
    phase: 3,
    summary: "Les mots les plus utiles de l'anglais, classés par niveau et par fréquence réelle.",
    features: [
      "Une fiche complète par mot : sens, prononciation, exemples, pièges",
      "Des filtres par niveau, fréquence et catégorie",
      "L'ajout de tes propres mots",
    ],
  },
  review: {
    title: "Réviser",
    phase: 4,
    summary: "Des sessions de 20 mots, choisis selon ce que tu risques d'oublier.",
    features: [
      "Un premier parcours à 1, 3, 7 et 21 jours",
      "Des intervalles qui s'adaptent ensuite à ta mémoire",
      "Un bilan à la fin de chaque session",
    ],
  },
  grammar: {
    title: "Grammaire",
    phase: 5,
    summary: "Les cinq temps prioritaires, puis un parcours du débutant à l'avancé.",
    features: [
      "Des explications en français et en anglais simple",
      "Des exercices progressifs",
      "Les verbes irréguliers et les modaux",
    ],
  },
  tutor: {
    title: "Prof IA",
    phase: 6,
    summary: "Un professeur patient qui connaît ton niveau, tes mots et tes difficultés.",
    features: [
      "Écouter, lire, parler et écrire",
      "Des corrections rares et utiles, jamais à chaque faute",
      "Un bilan après chaque conversation",
    ],
  },
  practice: {
    title: "Pratique",
    phase: 7,
    summary: "Des exercices au choix pour travailler la compétence qui te manque.",
    features: [
      "Écoute avec accents britannique, américain et australien",
      "Lectures suivies de questions",
      "Jeux de rôle et production écrite",
    ],
  },
  progress: {
    title: "Progrès",
    phase: 8,
    summary: "Tes courbes, tes tests et un bilan mensuel. Tes premiers chiffres sont déjà sur l'accueil.",
    features: [
      "L'évolution de chaque compétence",
      "Des tests réguliers pour estimer ton niveau",
      "Tes difficultés les plus fréquentes",
    ],
  },
} as const;

export type UpcomingSection = keyof typeof UPCOMING_SECTIONS;
