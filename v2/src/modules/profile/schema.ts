import { z } from "zod";
import { ACCENTS, DAILY_MINUTES, INTERESTS, LEARNING_REASONS, THEMES } from "./options";

function values<T extends string>(options: ReadonlyArray<{ value: T }>) {
  return options.map((option) => option.value) as [T, ...T[]];
}

const displayName = z
  .string()
  .trim()
  .min(1, "Indique ton prénom ou un pseudo.")
  .max(60, "60 caractères maximum.");

const timezone = z.string().refine((value) => {
  try {
    new Intl.DateTimeFormat("fr", { timeZone: value });
    return true;
  } catch {
    return false;
  }
}, "Fuseau horaire inconnu.");

const interests = z.array(z.enum(values(INTERESTS)));
const learningReason = z.enum(values(LEARNING_REASONS), "Choisis une réponse.");
const accent = z.enum(values(ACCENTS), "Choisis un accent.");

export const dailyMinutesSchema = z
  .enum(values(DAILY_MINUTES), "Choisis une durée.")
  .transform(Number);

export const onboardingSchema = z.object({
  displayName,
  learningReason,
  interests,
  timezone,
  accent,
  dailyMinutes: dailyMinutesSchema,
});

export const profileSchema = z.object({ displayName, learningReason, interests, timezone });

export const preferencesSchema = z.object({
  theme: z.enum(values(THEMES), "Choisis un thème."),
  accent,
});
