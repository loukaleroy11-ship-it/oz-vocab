import { z } from "zod";
import { WORD_CLASSES, type WordClass } from "./domain";

const classValues = WORD_CLASSES.map(({ value }) => value) as [WordClass, ...WordClass[]];

const optionalText = (max: number) =>
  z
    .string()
    .trim()
    .max(max, `${max} caractères maximum.`)
    .transform((value) => value || null);

/** Mêmes limites que save_personal_word dans la base. */
export const personalWordSchema = z
  .object({
    lemma: z.string().trim().min(1, "Écris le mot en anglais.").max(80, "80 caractères maximum."),
    wordClass: z.enum(classValues, "Choisis une nature."),
    translation: z.string().trim().min(1, "Écris une traduction.").max(300, "300 caractères maximum."),
    definition: optionalText(500),
    note: optionalText(500),
    exampleEn: optionalText(300),
    exampleFr: optionalText(300),
  })
  .superRefine((word, context) => {
    if (word.exampleEn && !word.exampleFr) {
      context.addIssue({ code: "custom", path: ["exampleFr"], message: "Ajoute la traduction de l'exemple." });
    }
    if (word.exampleFr && !word.exampleEn) {
      context.addIssue({ code: "custom", path: ["exampleEn"], message: "Ajoute l'exemple en anglais." });
    }
  })
  .transform(({ translation, ...word }, context) => {
    // « maison ; foyer » donne une traduction principale et une alternative.
    const [main = "", ...alternatives] = translation.split(";").map((part) => part.trim()).filter(Boolean);
    if (!main || main.length > 120 || alternatives.length > 10) {
      context.addIssue({
        code: "custom",
        path: ["translation"],
        message: main ? "Sépare les traductions par un point-virgule, onze au maximum." : "Écris une traduction.",
      });
      return z.NEVER;
    }
    return { ...word, translation: main, alternatives };
  });
