import { recordingKey } from "../../src/modules/vocabulary/recording-key.mjs";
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

test("écouter un mot avec son enregistrement, sans voix sur l'appareil", async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window, "speechSynthesis", { value: { getVoices: () => [] } });
    const played: string[] = [];
    Object.assign(window, { played });
    const play = HTMLMediaElement.prototype.play;
    HTMLMediaElement.prototype.play = function () {
      const path = new URL(this.src).pathname;
      this.addEventListener("ended", () => played.push(path), { once: true });
      this.addEventListener("error", () => played.push(`${path} : ${this.error?.message}`), { once: true });
      return play.call(this);
    };
  });
  await signUp(page, newEmail());
  await onboard(page, "Farid");
  await page.goto("/vocabulary?q=beach");
  await page.getByRole("link", { name: /^beach/ }).click();

  const played = () => page.evaluate(() => (window as unknown as { played: string[] }).played);
  const listenTo = async (button: string, text: string, accent: string) => {
    const path = `/audio/${accent}/${recordingKey(text)}.mp3`;
    // Safari n'accepte un son que si le serveur sait en envoyer un morceau.
    const piece = await page.request.get(path, { headers: { Range: "bytes=0-1" } });
    expect(piece.status()).toBe(206);
    expect(piece.headers()["content-type"]).toBe("audio/mpeg");
    await page.getByRole("button", { name: button }).click();
    // Le son va jusqu'au bout.
    await expect.poll(played, { timeout: 10_000 }).toContain(path);
  };
  await listenTo("Écouter avec l'accent britannique", "beach", "en-GB");
  await listenTo("Écouter avec l'accent américain", "beach", "en-US");
  await listenTo("Écouter : Let's go to the beach!", "Let's go to the beach!", "en-GB");
  await page.getByRole("button", { name: "Écouter avec l'accent australien" }).click();
  await expect(page.getByText("tu entends l'accent britannique")).toBeVisible();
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
