import { describe, expect, it } from "vitest";
import { describeDevice, feedbackSchema } from "@/modules/feedback/domain";

describe("feedbackSchema", () => {
  it("demande un sujet et un message", () => {
    expect(feedbackSchema.safeParse({ message: "Bonjour", page: "/" }).success).toBe(false);
    expect(feedbackSchema.safeParse({ kind: "idea", message: "   ", page: "/" }).success).toBe(false);
  });

  it("ignore une page inattendue sans perdre l'avis", () => {
    const parsed = feedbackSchema.parse({ kind: "bug", message: "Ça bloque", page: "https://exemple.fr" });
    expect(parsed.page).toBe("");
  });
});

describe("describeDevice", () => {
  it.each([
    ["Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Version/18.0 Mobile/15E148 Safari/604.1", "iPhone, Safari"],
    ["Mozilla/5.0 (Linux; Android 14; Pixel 7) Chrome/140.0.0.0 Mobile Safari/537.36", "Android, Chrome"],
    ["Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/140.0.0.0 Safari/537.36 Edg/140.0", "Windows, Edge"],
    [null, "Appareil inconnu"],
  ])("résume %j", (userAgent, expected) => {
    expect(describeDevice(userAgent)).toBe(expected);
  });
});
