import { expect, test } from "@playwright/test";
import { expectNoOverflow, newEmail, signUp } from "./helpers";

test("le test de niveau suit la création du compte et remplit le tableau de bord", async ({ page }) => {
  test.slow();
  await signUp(page, newEmail());
  await page.getByLabel("Comment veux-tu qu'on t'appelle ?").fill("Inès");
  await page.getByText("Voyager", { exact: true }).click();
  await page.getByRole("button", { name: "Commencer" }).click();
  await expect(page.getByRole("heading", { name: "Quel est ton niveau ?" })).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Commencer le test" }).click();

  for (let question = 1; question <= 19; question++) {
    await expect(page.getByText(`Question ${question} sur 19`)).toBeVisible();
    await expectNoOverflow(page);
    if (question === 1) {
      await page.getByRole("button", { name: "Valider" }).click();
      await expect(page.getByText("Choisis une réponse.")).toBeVisible();
    }
    // Quitter puis revenir : le test reprend à la même question.
    if (question === 3) {
      await page.goto("/dashboard");
      await page.getByRole("link", { name: "Passer le test de niveau" }).click();
      await expect(page.getByText("Question 3 sur 19")).toBeVisible();
    }
    await page.getByText("Je ne sais pas", { exact: true }).click();
    await page.getByRole("button", { name: "Valider" }).click();
  }

  await expect(page.getByRole("heading", { level: 1, name: "Ton niveau à l'écrit : A1" })).toBeVisible();
  await expect(page.getByText("0 bonne réponse sur 7").first()).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("link", { name: "Voir les mots A1" }).click();
  await expect(page).toHaveURL(/niveau=A1/);

  await page.goto("/dashboard");
  await expect(page.getByText("À évaluer")).toHaveCount(3);
  await expect(page.getByRole("link", { name: "Voir mon résultat" })).toBeVisible();
});
