import { expect, test } from "@playwright/test";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

test("le défi du jour se joue contre la montre et garde le score", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Zoé");
  await page.getByRole("link", { name: "Relever le défi" }).click();
  await page.waitForURL("/challenge");
  await expectNoOverflow(page);
  // Le temps n'avance que sur commande : une machine lente ne saute pas de question.
  await page.clock.install();
  await page.clock.pauseAt(Date.now() + 5000);
  await page.getByRole("button", { name: "C'est parti" }).click();
  await expect(page.getByRole("timer")).toBeVisible();

  const choices = page.locator("main .grid > button");
  const title = page.getByRole("heading", { level: 1 });
  let right = 0;
  for (let turn = 0; turn < 6; turn++) {
    await expect(choices).toHaveCount(4);
    await expect(choices.first()).toHaveAttribute("aria-disabled", "false");
    await expectNoOverflow(page);
    const question = await title.textContent();
    await choices.first().click();
    const verdict = page.locator("main p[role=status].sr-only");
    await expect(verdict).toHaveText(/Juste|Non, c'était/);
    if ((await verdict.textContent()) === "Juste.") right++;
    await page.clock.runFor(1700);
    await expect(title).not.toHaveText(question!);
  }
  await page.clock.runFor(120_000);
  const heading = right === 0 ? "Temps écoulé" : right === 1 ? "1 bonne réponse !" : `${right} bonnes réponses !`;
  await expect(title).toHaveText(heading);
  await expectNoOverflow(page);

  await page.getByRole("link", { name: "Retour à l'accueil" }).click();
  await expect(page.getByText(`Ton score aujourd'hui : ${right}. Ton record : ${right}.`)).toBeVisible();

  // Le défi ne touche pas aux révisions.
  await page.goto("/review");
  await expect(page.getByText("10 nouveaux mots.")).toBeVisible();
});

test("les sons de jeu se coupent et le choix est gardé", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Noé");
  await page.goto("/challenge");
  const toggle = page.getByRole("button", { name: "Sons de jeu" });
  await expect(toggle).toHaveAttribute("aria-pressed", "true");
  await toggle.click();
  await expect(toggle).toHaveAttribute("aria-pressed", "false");
  await page.reload();
  await expect(toggle).toHaveAttribute("aria-pressed", "false");
});
