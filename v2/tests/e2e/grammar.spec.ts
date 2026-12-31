import { expect, test } from "@playwright/test";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

test("lire une leçon, faire ses exercices et retrouver son résultat", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Lina");
  await page.goto("/grammar");
  await expect(page.getByText("0 leçon acquise sur 29.")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("link", { name: /Le verbe to be/ }).click();
  await expect(page.getByRole("heading", { name: "Erreurs fréquentes" })).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("link", { name: "Faire les exercices" }).click();

  const heading = page.getByRole("heading", { level: 1 });
  const main = page.getByRole("main");
  // Bonne réponse à chaque question ; une seule est ratée volontairement.
  const choices: Record<string, string> = { Canada: "are", "six years": "has", chairs: "are" };
  for (let number = 1; number <= 6; number++) {
    await expect(page.getByText(`Exercice ${number} sur 6`)).toBeVisible();
    await expectNoOverflow(page);
    const text = (await main.textContent())!;
    const choice = Object.keys(choices).find((key) => text.includes(key));
    if (choice) await page.getByRole("button", { name: choices[choice], exact: true }).click();
    else if (text.includes("Remets les mots")) {
      await expect(page.getByText("Est-ce que ton frère est à la maison ?")).toBeVisible();
      for (const word of ["is", "your", "brother", "at", "home"]) {
        await page.getByRole("group", { name: "Mots à placer" }).getByRole("button", { name: word, exact: true }).click();
      }
      await page.getByRole("button", { name: "Vérifier" }).click();
    } else {
      await page.getByLabel("Ta réponse").fill(text.includes("faim") ? "I am hungry." : "am not");
      await page.keyboard.press("Enter");
    }
    await expect(heading).toHaveText(choice === "six years" ? "Pas encore. Voici la réponse." : "C'est juste.");
    if (choice === "six years") await expect(page.getByText("My daughter is six years old.")).toBeVisible();
    await expectNoOverflow(page);
    await page.getByRole("button", { name: /Continuer|Voir le résultat/ }).click();
  }
  await expect(heading).toHaveText("5 sur 6");
  await page.getByRole("link", { name: "Toutes les leçons" }).click();
  await expect(page.getByText("1 leçon acquise sur 29.")).toBeVisible();
  await page.goto("/dashboard");
  await expect(page.getByText("Jours d'affilée").locator("..")).toContainText("1");
});

test("les verbes irréguliers tiennent sur l'écran et s'exercent par séries de dix", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Noé");
  await page.goto("/grammar/irregular-verbs");
  await expect(page.getByRole("row", { name: /go.*went.*gone/ })).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("link", { name: "Faire les exercices" }).first().click();
  await expect(page.getByText("Exercice 1 sur 10")).toBeVisible();
  await page.getByRole("button", { name: "Je ne sais pas" }).click();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Pas encore. Voici la réponse.");
  await page.goto("/grammar/inconnue");
  await expect(page.getByText(/introuvable/i).first()).toBeVisible();
});
