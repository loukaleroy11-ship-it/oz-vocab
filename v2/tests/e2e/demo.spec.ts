import { expect, test, type Page } from "@playwright/test";
import { expectNoOverflow } from "./helpers";

const title = (page: Page) => page.getByRole("heading", { level: 1 });
const go = (page: Page) => page.getByRole("button", { name: "Continuer", exact: true });

/** Répond à tout, sans chercher à avoir juste, et rend la suite des exercices rencontrés. */
async function playLesson(page: Page) {
  const kinds: string[] = [];
  for (let step = 0; step < 12; step++) {
    const progress = page.getByRole("progressbar", { name: "Avancement de la leçon" });
    await expect(title(page)).toHaveText(/Que veut dire|Complète la phrase|Relie chaque mot|Leçon terminée/);
    const heading = (await title(page).textContent())!;
    if (heading.startsWith("Leçon terminée")) break;
    await expect(progress).toHaveAttribute("value", String(step));
    await expectNoOverflow(page);
    if (heading.startsWith("Que veut dire")) {
      kinds.push("deviner");
      await page.locator("main .grid > button").first().click();
      await go(page).click();
    } else if (heading.startsWith("Complète")) {
      kinds.push("trou");
      await page.getByRole("button", { name: "Un indice" }).click();
      await page.getByRole("button", { name: "Voir quatre choix" }).click();
      await page.locator("main .grid > button").first().click();
      await go(page).click();
    } else {
      kinds.push("paires");
      const english = page.getByRole("group", { name: "Mots anglais" }).getByRole("button");
      const french = page.getByRole("group", { name: "Traductions" }).getByRole("button");
      for (let row = 0; row < 5; row++) {
        for (let place = 0; place < 5; place++) {
          if ((await french.nth(place).getAttribute("aria-disabled")) === "true") continue;
          await english.nth(row).click();
          await french.nth(place).click();
          // Le dernier mot vide le tableau, et la suite arrive toute seule.
          if (row === 4 || (await french.nth(place).getAttribute("aria-disabled")) === "true") break;
        }
      }
      if (step < 9) await expect(progress).toHaveAttribute("value", String(step + 1));
      else await expect(title(page)).toHaveText("Leçon terminée !");
    }
  }
  await expect(title(page)).toHaveText("Leçon terminée !");
  await expectNoOverflow(page);
  return kinds;
}

test("la démonstration peut s'ouvrir sur une page précise, où la phrase à remettre en ordre est traduite", async ({ page }) => {
  await page.goto("/essai?vers=/grammar/word-order/practice");
  await page.waitForURL("/grammar/word-order/practice", { timeout: 30_000 });
  await expect(title(page)).toHaveText("Remets les mots dans l'ordre.");
  await expect(page.getByText("J'ai un petit chien noir.")).toBeVisible();
  await expectNoOverflow(page);
  await page.goto("/essai?vers=//evil.example");
  await expect(page).toHaveURL("/dashboard");
});

test("la démonstration s'ouvre sur l'accueil, puis la journée enchaîne mots et exercices", async ({ page }) => {
  test.setTimeout(150_000);
  await page.goto("/essai");
  await page.waitForURL("/dashboard", { timeout: 30_000 });
  await expect(title(page)).toHaveText("Bonjour Démo");
  await expect(page.getByText("Tout est prêt. Commence par quelques mots")).toBeVisible();

  // Les exercices attendent la première leçon.
  await page.goto("/review/lesson");
  await expect(page).toHaveURL("/review");
  await expect(page.getByRole("heading", { name: "Première leçon du jour" })).toBeVisible();
  await expect(page.getByText("10 nouveaux mots.")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Commencer la leçon" }).click();
  await page.waitForURL("/review/session");
  await expect(title(page)).toHaveText("Nouveau mot");

  for (let done = 0; done < 10; done++) {
    await expect(page.getByRole("progressbar")).toHaveAttribute("value", String(done));
    while ((await title(page).textContent()) === "Nouveau mot") {
      const word = page.locator("main p[lang=en]").first();
      const before = `${await title(page).textContent()} ${await word.textContent()}`;
      await go(page).click();
      await expect.poll(async () => `${await title(page).textContent()} ${await word.textContent()}`).not.toBe(before);
    }
    await page.locator("main .grid > button").first().click();
    const isRight = (await title(page).textContent())!.startsWith("C'est juste");
    await page.getByRole("button", { name: isRight ? "Je connais dans 2 jours" : "J'ai eu des difficultés" }).click();
  }
  await page.waitForURL(/\/review\/[0-9a-f-]{36}$/);
  await expectNoOverflow(page);
  await page.getByRole("link", { name: "Faire les exercices" }).click();
  await page.waitForURL("/review/lesson");

  const first = await playLesson(page);
  expect(new Set(first)).toEqual(new Set(["deviner", "trou", "paires"]));
  await page.getByRole("button", { name: "Nouvelle leçon" }).click();
  await expect(title(page)).not.toHaveText("Leçon terminée !");
  await playLesson(page);

  // De nouvelles leçons restent ouvertes, et seules les dix réponses de la première comptent.
  await page.getByRole("link", { name: "Retour à Réviser" }).click();
  await expect(page.getByRole("link", { name: "Nouvelle leçon" })).toBeVisible();
  await expect(page.getByText("Il reste aussi 10 nouveaux mots.")).toBeVisible();
  await expect(page.getByRole("button", { name: "Apprendre d'autres mots" })).toBeVisible();
  const { review_history: answers } = await page.request.get("/api/account/export").then((response) => response.json());
  expect(answers).toHaveLength(10);
  await expectNoOverflow(page);

  // Le lien reprend la démonstration en cours ; « neuf » repart d'un premier jour.
  await page.goto("/essai");
  await expect(page).toHaveURL("/dashboard");
  await page.goto("/essai?neuf=1");
  await page.waitForURL("/dashboard", { timeout: 30_000 });
  await page.goto("/review");
  await expect(page.getByRole("heading", { name: "Première leçon du jour" })).toBeVisible();
});
