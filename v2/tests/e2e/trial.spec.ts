import { expect, test } from "@playwright/test";
import { expectNoOverflow, logIn, newEmail, onboard, PASSWORD, readLink, signUp } from "./helpers";

test("essayer sans compte, puis garder sa progression dans un compte", async ({ page, browser }) => {
  await page.goto("/");
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Essayer sans compte" }).click();
  await page.waitForURL("/onboarding");
  await onboard(page, "Zoé");
  await expect(page.getByText("Tu essaies Oz Vocab sans compte")).toBeVisible();
  await expectNoOverflow(page);

  // Un vrai essai : le test, les révisions, la grammaire et les avis sont ouverts.
  for (const path of ["/placement", "/vocabulary", "/review", "/grammar"]) {
    const response = await page.goto(path);
    expect(response?.status()).toBe(200);
    await expect(page).toHaveURL(path);
  }
  const before = await page.request.get("/api/account/export").then((response) => response.json());
  expect(before.profiles[0].display_name).toBe("Zoé");

  await page.goto("/profile");
  await expect(page.getByRole("heading", { name: "Mot de passe" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Se déconnecter" })).toHaveCount(0);

  await page.getByRole("link", { name: "Créer mon compte pour la garder" }).click();
  await expect(page.getByRole("heading", { name: "Garde ta progression" })).toBeVisible();
  await expectNoOverflow(page);
  const email = newEmail();
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Mot de passe", { exact: true }).fill(PASSWORD);
  await page.getByRole("button", { name: "Créer mon compte" }).click();
  await expect(page.getByText("Ouvre ta boîte mail")).toBeVisible();
  // L'e-mail s'ouvre souvent dans un autre navigateur que celui de l'essai.
  const mailApp = await browser.newContext();
  const mailPage = await mailApp.newPage();
  await mailPage.goto(await readLink(page.request, email, "email_change"));
  await mailPage.getByRole("button", { name: "Activer mon compte" }).click();
  await mailPage.waitForURL("/dashboard");
  await expect(mailPage.getByRole("heading", { name: "Bonjour Zoé" })).toBeVisible();
  await mailApp.close();

  // L'appareil de l'essai comprend que le compte est créé.
  await page.goto("/signup");
  await page.waitForURL("/dashboard");
  await expect(page.getByRole("heading", { name: "Bonjour Zoé" })).toBeVisible();
  await expect(page.getByText("Tu essaies Oz Vocab sans compte")).toHaveCount(0);

  const after = await page.request.get("/api/account/export").then((response) => response.json());
  expect(after.profiles).toEqual(before.profiles);
  expect(after.learning_goals).toEqual(before.learning_goals);
  expect(after.email).toBe(email);

  const otherDevice = await browser.newContext();
  const otherPage = await otherDevice.newPage();
  await logIn(otherPage, email);
  await expect(otherPage.getByRole("heading", { name: "Bonjour Zoé" })).toBeVisible();
  await otherDevice.close();
});

test("laisser la place à une autre personne sur le même appareil", async ({ page }) => {
  // Un essai : on prévient avant de perdre la progression.
  await page.goto("/");
  await page.getByRole("button", { name: "Essayer sans compte" }).click();
  await page.waitForURL("/onboarding");
  await onboard(page, "Inès");
  await page.goto("/");
  await page.getByRole("button", { name: "Changer d'utilisateur" }).click();
  await expect(page.getByText("sa progression sera perdue")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Annuler" }).click();
  await page.goto("/dashboard");
  await expect(page.getByRole("heading", { name: "Bonjour Inès" })).toBeVisible();
  await page.goto("/");
  await page.getByRole("button", { name: "Changer d'utilisateur" }).click();
  await page.getByRole("button", { name: "Continuer sans garder" }).click();
  await expect(page.getByRole("button", { name: "Essayer sans compte" })).toBeVisible();

  // Un compte : il se retrouve en se reconnectant, et rien n'en reste pour la personne suivante.
  const email = newEmail();
  await signUp(page, email);
  await onboard(page, "Jade");
  await page.goto("/");
  await page.getByRole("button", { name: "Changer d'utilisateur" }).click();
  await expect(page.getByRole("link", { name: "Créer mon compte" })).toBeVisible();
  await page.goto("/dashboard");
  await expect(page).toHaveURL(/\/login/);
  await logIn(page, email);
  await expect(page.getByRole("heading", { name: "Bonjour Jade" })).toBeVisible();
});

test("un essai s'efface depuis le profil", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Essayer sans compte" }).click();
  await page.waitForURL("/onboarding");
  await onboard(page, "Yann");
  await page.goto("/profile");
  await page.getByRole("button", { name: "Effacer mon essai" }).click();
  await page.getByRole("button", { name: "Effacer définitivement" }).click();
  await page.waitForURL("/");
  await expect(page.getByRole("button", { name: "Essayer sans compte" })).toBeVisible();
  await page.goto("/dashboard");
  await expect(page).toHaveURL(/\/login/);
});
