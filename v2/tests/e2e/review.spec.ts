import { expect, test, type Page } from "@playwright/test";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

const progress = (page: Page) => page.getByRole("progressbar", { name: "Avancement de la session" });
const title = (page: Page) => page.getByRole("heading", { level: 1 });

/** Avance jusqu'à la prochaine question, en notant la traduction des mots découverts. */
async function reachQuestion(page: Page, known: Map<string, string>) {
  const screen = async () => [await title(page).textContent(), await page.locator("main p[lang=en]").first().textContent()];
  while ((await title(page).textContent()) === "Nouveau mot") {
    const before = await screen();
    const word = await page.locator("main p[lang=en]").first().textContent();
    if (!known.has(word!)) {
      known.set(word!, (await page.locator("main p.text-xl").first().textContent())!);
      await expectNoOverflow(page);
    }
    await page.getByRole("button", { name: "Continuer", exact: true }).click();
    await expect.poll(screen).not.toEqual(before);
  }
}

test("une session de révision se fait, se reprend et donne un bilan", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Inès");
  await page.getByRole("link", { name: "Réviser" }).last().click();
  await expect(page.getByText("10 nouveaux mots.")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Réviser" }).click();
  await page.waitForURL("/review/session");

  const known = new Map<string, string>();
  for (let done = 0; done < 10; done++) {
    // Fermer puis rouvrir en cours de route : la session reprend au même point.
    if (done === 4) {
      // L'écran n'avance qu'une fois la réponse enregistrée.
      await expect(progress(page)).toHaveAttribute("value", "4");
      await page.goto("/review");
      await expect(page.getByText("il reste 6 mots")).toBeVisible();
      await page.getByRole("button", { name: "Reprendre" }).click();
      await page.waitForURL("/review/session");
    }
    await expect(progress(page)).toHaveAttribute("value", String(done));
    await reachQuestion(page, known);
    await expect(title(page)).toHaveText("Que veut dire ce mot ?");
    await expectNoOverflow(page);
    if (done === 0) {
      await page.getByRole("button", { name: "Je ne sais pas" }).click();
      await expect(title(page)).toHaveText("Pas encore. Voici la réponse.");
      await expect(page.getByRole("button", { name: /Je connais/ })).toHaveCount(0);
      await page.getByRole("button", { name: "Je ne connais pas demain" }).click();
    } else {
      const word = (await page.locator("main p[lang=en]").first().textContent())!;
      const expected = known.get(word)!;
      const choices = await page.locator("main .grid > button").allTextContents();
      const right = choices.find((choice) => expected === choice || expected.startsWith(`${choice}, `))!;
      await page.getByRole("button", { name: right, exact: true }).click();
      await expect(title(page)).toHaveText("C'est juste.");
      await page.getByRole("button", { name: done === 1 ? /difficultés/ : "Je connais dans 2 jours" }).click();
    }
  }

  await page.waitForURL(/\/review\/[0-9a-f-]{36}$/);
  await expect(page.getByRole("heading", { name: "Session terminée" })).toBeVisible();
  await expect(page.getByText("9 sur 10")).toBeVisible();
  await expect(page.getByRole("heading", { name: "À retravailler" })).toBeVisible();
  await expectNoOverflow(page);

  await page.goto("/dashboard");
  await expect(page.getByText("1 / 1")).toBeVisible();
  await page.goto("/review");
  await expect(page.getByRole("heading", { name: "Les sept prochains jours" })).toBeVisible();
});

test("un mot oublié est repris en fin de session", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Hugo");
  await page.goto("/review");
  await page.getByRole("button", { name: "Réviser" }).click();
  await page.waitForURL("/review/session");
  for (let done = 0; done < 10; done++) {
    await expect(progress(page)).toHaveAttribute("value", String(done));
    await reachQuestion(page, new Map());
    await page.getByRole("button", { name: "Je ne sais pas" }).click();
    await page.getByRole("button", { name: /Je ne connais pas/ }).click();
  }
  await expect(title(page)).toHaveText("Comment le dit-on en anglais ?");
  await page.getByRole("button", { name: "Je ne sais pas" }).click();
  await expect(page.getByRole("button", { name: /Je ne connais pas/ })).toHaveCount(0);
  await page.getByRole("button", { name: "Continuer", exact: true }).click();
  await expect(title(page)).toHaveText("Comment le dit-on en anglais ?");
  // Les dix réponses sont déjà enregistrées : la reprise est facultative.
  await page.goto("/review");
  await expect(page.getByText("Rien à réviser pour l'instant. Prochaine révision demain.")).toBeVisible();
});
