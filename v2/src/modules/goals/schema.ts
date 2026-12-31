import { z } from "zod";
import { dailyMinutesSchema } from "@/modules/profile/schema";
import { GOALS, type GoalKind, type GoalTargets } from "./options";

function targetOf(kind: GoalKind) {
  const choices: readonly number[] = GOALS.find((goal) => goal.kind === kind)!.choices;
  return z.coerce
    .number("Choisis une valeur proposée.")
    .refine((value) => choices.includes(value), "Choisis une valeur proposée.");
}

export const goalsSchema = z
  .object({
    dailyMinutes: dailyMinutesSchema,
    new_words: targetOf("new_words"),
    review_sessions: targetOf("review_sessions"),
    conversation_minutes: targetOf("conversation_minutes"),
    reading_minutes: targetOf("reading_minutes"),
    grammar_minutes: targetOf("grammar_minutes"),
  })
  .transform(({ dailyMinutes, ...values }) => {
    const targets: GoalTargets = {};
    for (const { kind } of GOALS) {
      if (values[kind] > 0) targets[kind] = values[kind];
    }
    return { dailyMinutes, targets };
  });
