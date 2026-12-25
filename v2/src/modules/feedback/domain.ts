import { z } from "zod";

export const FEEDBACK_KINDS = [
  { value: "bug", label: "Quelque chose ne marche pas" },
  { value: "content", label: "Une erreur dans un mot ou une leçon" },
  { value: "idea", label: "Une idée" },
  { value: "other", label: "Autre" },
] as const;

const KIND_VALUES = FEEDBACK_KINDS.map(({ value }) => value);

export const feedbackSchema = z.object({
  kind: z.enum(KIND_VALUES, "Choisis un sujet."),
  message: z
    .string()
    .trim()
    .min(3, "Écris ton avis.")
    .max(2000, "2 000 caractères au maximum."),
  page: z.string().startsWith("/").max(200).catch(""),
});

/** Résume l'appareil pour la lecture des avis, par exemple « iPhone, Safari ». */
export function describeDevice(userAgent: string | null) {
  if (!userAgent) return "Appareil inconnu";
  const find = (names: [RegExp, string][]) => names.find(([pattern]) => pattern.test(userAgent))?.[1];
  const system = find([
    [/iPhone/, "iPhone"],
    [/iPad/, "iPad"],
    [/Android/, "Android"],
    [/Windows/, "Windows"],
    // Un iPad récent se présente comme un Mac.
    [/Macintosh/, "Mac ou iPad"],
    [/Linux/, "Linux"],
  ]);
  const browser = find([
    [/Edg/, "Edge"],
    [/Firefox|FxiOS/, "Firefox"],
    [/SamsungBrowser/, "Samsung Internet"],
    [/Chrome|CriOS/, "Chrome"],
    [/Safari/, "Safari"],
  ]);
  return [system, browser].filter(Boolean).join(", ") || "Appareil inconnu";
}
