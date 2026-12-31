export const GOALS = [
  {
    kind: "new_words",
    label: "Nouveaux mots",
    unit: "mots",
    choices: [0, 10, 20, 30],
  },
  {
    kind: "review_sessions",
    label: "Révision",
    unit: "session",
    choices: [0, 1],
  },
  {
    kind: "conversation_minutes",
    label: "Conversation",
    unit: "min",
    choices: [0, 10, 15, 20],
  },
  {
    kind: "reading_minutes",
    label: "Lecture",
    unit: "min",
    choices: [0, 15],
  },
  {
    kind: "grammar_minutes",
    label: "Grammaire",
    unit: "min",
    choices: [0, 10],
  },
] as const;

export type GoalKind = (typeof GOALS)[number]["kind"];
export type GoalTargets = Partial<Record<GoalKind, number>>;
