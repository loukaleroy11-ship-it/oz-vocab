import { expect, test } from "@playwright/test";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

test("les pages privées exigent une connexion", async ({ page, request }) => {
  for (const path of ["/dashboard", "/vocabulary", "/placement", "/onboarding", "/reset-password"]) {
    await page.goto(path);
    await expect(page).toHaveURL(/\/login/);
  }
  const response = await request.get("/api/account/export", { maxRedirects: 0 });
  expect(response.status()).toBe(307);
});

test("pendant l'essai, les moteurs de recherche sont priés de ne rien afficher", async ({ request }) => {
  for (const path of ["/", "/login", "/signup", "/manifest.webmanifest"]) {
    const response = await request.get(path);
    expect(response.headers()["x-robots-tag"]).toBe("noindex, nofollow");
  }
});

test("chaque section est accessible depuis le menu", async ({ page, isMobile }) => {
  await signUp(page, newEmail());
  await onboard(page, "Gaël");
  const nav = page.getByRole("navigation", { name: "Navigation principale" });

  for (const name of ["Vocabulaire", "Réviser", "Prof IA", "Grammaire", "Pratique", "Progrès", "Profil", "Accueil"]) {
    const isInMenu = ["Grammaire", "Pratique", "Progrès", "Profil"].includes(name);
    if (isMobile && isInMenu) await nav.getByRole("button", { name: "Plus" }).click();
    await nav.getByRole("link", { name }).click();
    const heading = name === "Accueil" ? "Bonjour Gaël" : name;
    await expect(page.getByRole("heading", { level: 1, name: heading })).toBeVisible();
    await expect(page.getByRole("dialog")).toBeHidden();
    await expectNoOverflow(page);
  }
});

test("les pages publiques s'affichent sur tous les écrans", async ({ page }) => {
  for (const path of ["/", "/login", "/signup", "/forgot-password", "/privacy", "/page-inconnue"]) {
    await page.goto(path);
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    await expectNoOverflow(page);
  }
});
