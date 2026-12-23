import { expect, test } from "@playwright/test";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

test("filtrer le catalogue, lire une fiche et l'ajouter à sa liste", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Ève");
  await page.goto("/vocabulary");
  const results = page.getByRole("region", { name: "Résultats" });
  await expect(results.getByRole("link", { name: /^the / })).toBeVisible();
  await expectNoOverflow(page);

  await page.getByLabel("Catégorie").selectOption({ label: "Phrasal verbs" });
  await page.waitForURL(/categorie=phrasal-verbs/);
  await expect(results.getByRole("link", { name: /give up/ })).toBeVisible();
  await expect(results.getByRole("link", { name: /^the / })).toBeHidden();
  await page.getByLabel("Niveau").selectOption("A1");
  await page.waitForURL(/niveau=A1/);
  await expect(results.getByRole("link", { name: /give up/ })).toBeHidden();

  // Recherche en français, sans accents.
  await page.goto("/vocabulary");
  await page.getByLabel("Chercher un mot").fill("ecole");
  await page.getByRole("button", { name: "Chercher" }).click();
  await results.getByRole("link", { name: /school/ }).click();

  await expect(page.getByRole("heading", { level: 1, name: "school" })).toBeVisible();
  await expect(page.getByText("/skuːl/").first()).toBeVisible();
  await expect(page.getByRole("button", { name: "Écouter avec l'accent australien" })).toBeVisible();
  await expect(page.getByText("Les enfants sont à l'école.")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Apprendre ce mot" }).click();
  await expect(page.getByText("Dans ta liste")).toBeVisible();

  await page.goto("/dashboard");
  await expect(page.getByText("1 / 10 mots")).toBeVisible();
  await page.getByRole("link", { name: "Voir ma liste" }).click();
  await expect(results.getByText("1 mot", { exact: true })).toBeVisible();
  await results.getByRole("link", { name: /school/ }).click();
  await page.getByRole("button", { name: "Retirer de ma liste" }).click();
  await expect(page.getByRole("button", { name: "Apprendre ce mot" })).toBeVisible();
});

test("écouter un mot avec l'accent demandé, ou savoir pourquoi c'est impossible", async ({ page }) => {
  // Voix simulées : les navigateurs de test n'en ont pas toujours.
  await page.addInitScript(() => {
    const spoken: string[] = [];
    let voices = [{ lang: "en-GB", name: "Test", localService: true, default: true, voiceURI: "test" }];
    Object.assign(window, { spoken, removeVoices: () => (voices = []) });
    Object.defineProperty(window, "speechSynthesis", {
      value: {
        getVoices: () => voices,
        cancel: () => {},
        speak: (utterance: { text: string; lang: string }) => spoken.push(`${utterance.lang} ${utterance.text}`),
        addEventListener: () => {},
        removeEventListener: () => {},
      },
    });
    Object.defineProperty(window, "SpeechSynthesisUtterance", {
      value: class {
        constructor(public text: string) {}
      },
    });
  });
  await signUp(page, newEmail());
  await onboard(page, "Farid");
  await page.goto("/vocabulary?q=beach");
  await page.getByRole("link", { name: /^beach/ }).click();

  await page.getByRole("button", { name: "Écouter avec l'accent britannique" }).click();
  await page.getByRole("button", { name: "Écouter : Let's go to the beach!" }).click();
  expect(await page.evaluate(() => (window as unknown as { spoken: string[] }).spoken)).toEqual([
    "en-GB beach",
    "en-GB Let's go to the beach!",
  ]);
  await page.getByRole("button", { name: "Écouter avec l'accent australien" }).click();
  await expect(page.getByText("tu entends l'accent britannique")).toBeVisible();
  await page.evaluate(() => (window as unknown as { removeVoices: () => void }).removeVoices());
  await page.getByRole("button", { name: "Écouter avec l'accent australien" }).click();
  await expect(page.getByText("Aucune voix anglaise n'est installée")).toBeVisible();
});

test("ajouter, modifier et supprimer un mot personnel", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Hugo");
  await page.goto("/vocabulary/new");
  await expectNoOverflow(page);

  await page.getByLabel("Mot ou expression en anglais").fill("School");
  await page.getByLabel("Traduction en français").fill("école");
  await page.getByRole("button", { name: "Ajouter à ma liste" }).click();
  await expect(page.getByText("Choisis une nature.")).toBeVisible();
  await page.getByLabel("Nature").selectOption({ label: "Nom" });
  await page.getByRole("button", { name: "Ajouter à ma liste" }).click();
  await expect(page.getByRole("link", { name: "Voir la fiche" })).toBeVisible();

  await page.goto("/vocabulary/new");
  await page.getByLabel("Mot ou expression en anglais").fill("billabong");
  await page.getByLabel("Traduction en français").fill("mare ; bras mort");
  await page.getByLabel("Nature").selectOption({ label: "Nom" });
  await page.getByRole("button", { name: "Ajouter à ma liste" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "billabong" })).toBeVisible();
  await expect(page.getByText("mare, bras mort")).toBeVisible();
  await expect(page.getByText("Dans ta liste")).toBeVisible();

  await page.getByRole("link", { name: "Modifier" }).click();
  await page.getByLabel("Note personnelle").fill("Entendu dans une chanson.");
  await page.getByRole("button", { name: "Enregistrer" }).click();
  await expect(page.getByText("Entendu dans une chanson.")).toBeVisible();

  await page.getByRole("link", { name: "Modifier" }).click();
  await page.getByText("Supprimer ce mot").click();
  await page.getByRole("button", { name: "Supprimer définitivement" }).click();
  await expect(page.getByText("Tu n'as pas encore ajouté de mot.")).toBeVisible();
});
