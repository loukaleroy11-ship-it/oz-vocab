import { expect, it } from "vitest";
import { buildCsp } from "@/lib/csp";

it("n'autorise en production ni script en ligne ni eval", () => {
  const csp = buildCsp("abc", "https://projet.supabase.co/chemin", false);
  const scripts = csp.split("; ").find((rule) => rule.startsWith("script-src"));
  expect(scripts).toBe("script-src 'self' 'nonce-abc' 'strict-dynamic'");
  expect(csp).toContain("connect-src 'self' https://projet.supabase.co;");
  expect(csp).toContain("frame-ancestors 'none'");
});
