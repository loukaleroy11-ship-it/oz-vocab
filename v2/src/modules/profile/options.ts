export const LEARNING_REASONS = [
  { value: "travel", label: "Voyager" },
  { value: "work", label: "Travailler" },
  { value: "studies", label: "Étudier" },
  { value: "relocation", label: "Vivre à l'étranger" },
  { value: "culture", label: "Films, séries, livres" },
  { value: "other", label: "Autre raison" },
] as const;

export const ACCENTS = [
  { value: "en-GB", label: "Britannique" },
  { value: "en-US", label: "Américain" },
  { value: "en-AU", label: "Australien" },
] as const;

export const THEMES = [
  { value: "system", label: "Automatique" },
  { value: "light", label: "Clair" },
  { value: "dark", label: "Sombre" },
] as const;

export const DAILY_MINUTES = [
  { value: "10", label: "10 min" },
  { value: "15", label: "15 min" },
  { value: "30", label: "30 min" },
  { value: "45", label: "45 min" },
  { value: "60", label: "1 h" },
] as const;

export const INTERESTS = [
  { value: "travel", label: "Voyages" },
  { value: "cooking", label: "Cuisine" },
  { value: "sport", label: "Sport" },
  { value: "music", label: "Musique" },
  { value: "cinema", label: "Cinéma et séries" },
  { value: "technology", label: "Technologie" },
  { value: "business", label: "Entreprise" },
  { value: "science", label: "Sciences" },
  { value: "nature", label: "Nature" },
  { value: "news", label: "Actualité" },
] as const;

export type Theme = (typeof THEMES)[number]["value"];
