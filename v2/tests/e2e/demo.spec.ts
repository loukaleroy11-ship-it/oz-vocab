import { expect, test, type Page } from "@playwright/test";
import { expectNoOverflow } from "./helpers";

const title = (page: Page) => page.getByRole("heading", { level: 1 });
const go = (page: Page) => page.getByRole("button", { name: "Continuer", exact: true });

/** Répond à tout, sans chercher à avoir juste, et rend la suite des exercices rencontrés. */
async function playLesson(page: Page, browserName: string) {
  const kinds: string[] = [];
  for (let step = 0; step < 12; step++) {
    const progress = page.getByRole("progressbar", { name: "Avancement de la leçon" });
    await expect(title(page)).toHaveText(/Que veut dire|Complète la phrase|Relie chaque mot|Écoute la phrase|Dis cette phrase|Écris cette phrase|Leçon terminée/);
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
    } else if (heading.startsWith("Écoute")) {
      kinds.push("écouter");
      await page.getByRole("button", { name: "Plus lentement" }).click();
      await expect(page.locator("main p[lang=en]")).toHaveCount(0);
      await page.locator("main .grid > button").first().click();
      await expect(page.locator("main p[lang=en]")).toBeVisible();
      await go(page).click();
    } else if (heading.startsWith("Dis")) {
      kinds.push("parler");
      await page.getByRole("button", { name: "Parler", exact: true }).click();
      const stop = page.getByRole("button", { name: "Arrêter" });
      const other = page.getByRole("button", { name: "Faire un autre exercice" });
      await expect(stop.or(other)).toBeVisible();
      // Le moteur de Safari, hors d'un vrai iPhone, n'a pas de micro : un autre exercice prend la place.
      if (await other.isVisible()) {
        expect(browserName).toBe("webkit");
        await other.click();
        await expect(title(page)).toHaveText(/Que veut dire|Complète la phrase/);
        step--;
        continue;
      }
      await page.waitForTimeout(500);
      await stop.click();
      await page.getByRole("button", { name: "Réécouter ma voix" }).click();
      await expect(page.getByRole("alert").filter({ hasText: "son" })).toHaveCount(0);
      await expectNoOverflow(page);
      await page.getByRole("button", { name: "Oui, c'est bon" }).click();
    } else if (heading.startsWith("Écris")) {
      kinds.push("écrire");
      await page.getByRole("button", { name: "Un indice" }).click();
      await page.getByLabel("Ta phrase").fill("This is surely something else");
      await page.getByRole("button", { name: "Vérifier" }).click();
      await expect(title(page)).toHaveText("Compare avec le modèle.");
      await expectNoOverflow(page);
      await page.getByRole("button", { name: "À retravailler" }).click();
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

test("la démonstration s'ouvre sur l'accueil, puis la journée enchaîne mots et exercices", async ({ page, browserName }) => {
  test.setTimeout(180_000);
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

  // Dix mots appris et le test de niveau : deux badges, annoncés jusqu'à ce qu'on les ait vus.
  const news = page.getByRole("region", { name: "2 nouveaux badges !" });
  await expect(news).toContainText("Point de départ, Premières graines");
  await news.getByRole("link", { name: "Voir mes badges" }).click();
  await page.waitForURL("/progress");
  await expect(page.getByRole("heading", { name: "Badges gagnés : 2 sur 14" })).toBeVisible();
  await expect(page.getByText("10 sur 50", { exact: true })).toBeVisible();
  await expectNoOverflow(page);
  await page.goBack();
  await expect(page.getByRole("link", { name: "Faire les exercices" })).toBeVisible();
  await expect(news).toHaveCount(0);
  await page.getByRole("link", { name: "Faire les exercices" }).click();
  await page.waitForURL("/review/lesson");

  const first = await playLesson(page, browserName);
  const kinds = ["deviner", "trou", "paires", "écouter", "écrire", "parler"];
  if (browserName === "webkit") kinds.pop(); // Ce moteur peut ne pas savoir enregistrer du tout.
  expect(first).toEqual(expect.arrayContaining(kinds));
  await page.getByRole("button", { name: "Nouvelle leçon" }).click();
  await expect(title(page)).not.toHaveText("Leçon terminée !");
  // Ne pas pouvoir écouter ou parler, dit une fois, retire tous les exercices oraux.
  await page.evaluate(() => {
    const user = Object.keys(localStorage).find((key) => key.startsWith("oz-badges-vus:"))!.split(":")[1];
    localStorage.setItem(`oz-limites:${user}`, JSON.stringify({ cannotListen: false, cannotSpeak: true }));
  });
  await page.reload();
  expect(await playLesson(page, browserName)).not.toContain("parler");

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
