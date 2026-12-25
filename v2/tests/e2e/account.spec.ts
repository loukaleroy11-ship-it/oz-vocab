import { expect, test } from "@playwright/test";
import { expectNoOverflow, logIn, newEmail, onboard, PASSWORD, readLink, signUp } from "./helpers";

test("inscription, accueil, puis données retrouvées sur un autre appareil", async ({ page, browser }) => {
  const errors: string[] = [];
  page.on("console", (message) => message.type() === "error" && errors.push(message.text()));
  page.on("pageerror", (error) => errors.push(error.message));

  const email = newEmail();
  await signUp(page, email);
  await expectNoOverflow(page);

  // Une erreur de saisie ne vide pas le formulaire.
  await page.getByText("Voyager", { exact: true }).click();
  await page.getByRole("button", { name: "Commencer" }).click();
  await expect(page.getByText("Indique ton prénom ou un pseudo.")).toBeVisible();
  await expect(page.getByRole("radio", { name: "Voyager" })).toBeChecked();

  await onboard(page, "Alice");
  await expect(page.getByRole("heading", { name: "Bonjour Alice" })).toBeVisible();
  await expect(page.getByText("0 / 10 mots")).toBeVisible();
  await expect(page.getByText("À évaluer")).toHaveCount(6);
  await expectNoOverflow(page);
  expect(errors).toEqual([]);

  const otherDevice = await browser.newContext();
  const otherPage = await otherDevice.newPage();
  await logIn(otherPage, email);
  await expect(otherPage.getByRole("heading", { name: "Bonjour Alice" })).toBeVisible();
  await otherDevice.close();
});

test("deux comptes ne se mélangent pas", async ({ browser }) => {
  const names = ["Bruno", "Chloé"];
  const pages = await Promise.all(names.map(async () => (await browser.newContext()).newPage()));
  await Promise.all(
    pages.map(async (page, index) => {
      await signUp(page, newEmail());
      await onboard(page, names[index]);
    }),
  );
  for (const [index, page] of pages.entries()) {
    const response = await page.request.get("/api/account/export");
    const data = await response.json();
    expect(data.profiles).toHaveLength(1);
    expect(data.profiles[0].display_name).toBe(names[index]);
    expect(data.learning_goals.length).toBeGreaterThan(0);
    await page.context().close();
  }
});

test("profil, objectifs et thème sont enregistrés", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Dina");
  await page.goto("/profile");
  await expectNoOverflow(page);

  await page.getByLabel("Prénom ou pseudo").fill("Dina B.");
  await page.getByRole("button", { name: "Enregistrer le profil" }).click();
  await expect(page.getByText("Profil enregistré.")).toBeVisible();

  await page.getByText("Sombre", { exact: true }).click();
  await page.getByRole("button", { name: "Enregistrer les préférences" }).click();
  await expect(page.getByText("Préférences enregistrées.")).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");

  await page.getByText("10 min", { exact: true }).first().click();
  await page.getByRole("button", { name: "Proposer des objectifs adaptés" }).click();
  await expect(page.getByRole("group", { name: "Conversation" }).getByRole("radio", { name: "Aucun" })).toBeChecked();
  await page.getByText("20 mots", { exact: true }).click();
  await page.getByRole("button", { name: "Enregistrer les objectifs" }).click();
  await expect(page.getByText("Objectifs enregistrés.")).toBeVisible();

  await page.goto("/dashboard");
  await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(page.getByRole("heading", { name: "Bonjour Dina B." })).toBeVisible();
  await expect(page.getByText("0 / 20 mots")).toBeVisible();
  await expect(page.getByText("0 / 10 min")).toHaveCount(0);
});

test("mot de passe oublié", async ({ page, browser }) => {
  const email = newEmail();
  await signUp(page, email);
  await onboard(page, "Emma");

  // Le lien est ouvert sur un autre appareil que celui de la demande.
  const phone = await browser.newContext();
  const phonePage = await phone.newPage();
  await phonePage.goto("/forgot-password");
  await phonePage.getByLabel("E-mail").fill(email);
  await phonePage.getByRole("button", { name: "Recevoir le lien" }).click();
  await expect(phonePage.getByText("Ouvre ta boîte mail")).toBeVisible();
  await phone.close();

  const laptop = await browser.newContext();
  const laptopPage = await laptop.newPage();
  const link = await readLink(laptopPage.request, email, "recovery");
  await laptopPage.goto(link);
  await laptopPage.getByRole("button", { name: "Choisir un mot de passe" }).click();
  await laptopPage.waitForURL("/reset-password");
  await laptopPage.getByLabel("Nouveau mot de passe", { exact: true }).fill("une autre phrase");
  await laptopPage.getByRole("button", { name: "Enregistrer" }).click();
  await laptopPage.waitForURL("/dashboard");
  await laptop.close();

  const check = await browser.newContext();
  const checkPage = await check.newPage();
  await logIn(checkPage, email, PASSWORD);
  await expect(checkPage.getByText("E-mail ou mot de passe incorrect.")).toBeVisible();
  await logIn(checkPage, email, "une autre phrase");
  await checkPage.waitForURL("/dashboard");

  // Un lien ne sert qu'une fois.
  await checkPage.context().clearCookies();
  await checkPage.goto(link);
  await checkPage.getByRole("button", { name: "Choisir un mot de passe" }).click();
  await expect(checkPage.getByText("Ce lien a expiré ou a déjà servi.")).toBeVisible();
  await check.close();
});

test("changement de mot de passe, déconnexion et suppression du compte", async ({ page }) => {
  const email = newEmail();
  await signUp(page, email);
  await onboard(page, "Farid");
  await page.goto("/profile");

  await page.getByLabel("Mot de passe actuel").fill("mauvais mot de passe");
  await page.getByLabel("Nouveau mot de passe").fill("encore une phrase");
  await page.getByRole("button", { name: "Changer le mot de passe" }).click();
  await expect(page.getByText("Mot de passe incorrect.")).toBeVisible();
  await page.getByLabel("Mot de passe actuel").fill(PASSWORD);
  await page.getByRole("button", { name: "Changer le mot de passe" }).click();
  await expect(page.getByText("Mot de passe changé.")).toBeVisible();

  await page.getByRole("button", { name: "Se déconnecter" }).click();
  await page.waitForURL("/login");
  await page.goto("/profile");
  await expect(page).toHaveURL("/login?next=%2Fprofile");
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Mot de passe", { exact: true }).fill("encore une phrase");
  await page.getByRole("button", { name: "Se connecter" }).click();
  await page.waitForURL("/profile");

  await page.getByRole("button", { name: "Supprimer mon compte" }).click();
  await page.getByLabel("Confirme avec ton mot de passe").fill("encore une phrase");
  await page.getByRole("button", { name: "Supprimer définitivement" }).click();
  await page.waitForURL("/");
  await logIn(page, email, "encore une phrase");
  await expect(page.getByText("E-mail ou mot de passe incorrect.")).toBeVisible();
});
