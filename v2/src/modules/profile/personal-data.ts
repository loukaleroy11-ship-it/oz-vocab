/**
 * Toutes les tables personnelles, avec une clé de tri stable pour la pagination.
 * Un test vérifie que cette liste reste complète.
 */
export const PERSONAL_TABLES = {
  profiles: "id",
  user_preferences: "user_id",
  user_roles: "role",
  learning_goals: "kind",
  user_vocabulary: "id",
  review_schedule: "user_vocabulary_id",
  review_sessions: "id",
  review_history: "id",
  grammar_attempts: "id",
  exercise_attempts: "id",
  placement_tests: "id",
  placement_test_answers: "id",
  skill_assessments: "id",
  ai_conversations: "id",
  ai_messages: "id",
  ai_feedback: "id",
  recurring_mistakes: "id",
  ai_learning_context: "user_id",
  ai_usage: "id",
  daily_activity: "day",
  achievements: "code",
  offline_sync_queue: "client_operation_id",
  user_downloaded_content: "content_id",
  user_feedback: "id",
} as const;
