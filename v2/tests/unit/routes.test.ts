import { describe, expect, it } from "vitest";
import { isPublicPath, safeNextPath } from "@/lib/routes";

describe("safeNextPath", () => {
  it("garde un chemin interne", () => {
    expect(safeNextPath("/profile?tab=1")).toBe("/profile?tab=1");
  });

  it.each(["https://evil.example", "//evil.example", "/\\evil.example", "/\t/evil.example", "javascript:alert(1)", "", null])(
    "refuse %j",
    (value) => {
      expect(safeNextPath(value)).toBe("/dashboard");
    },
  );
});

describe("isPublicPath", () => {
  it("ne rend publiques que les pages prévues", () => {
    expect(isPublicPath("/login")).toBe(true);
    expect(isPublicPath("/auth/confirm")).toBe(true);
    expect(isPublicPath("/dashboard")).toBe(false);
    expect(isPublicPath("/authentique")).toBe(false);
    expect(isPublicPath("/api/account/export")).toBe(false);
  });
});
