import { expect, test } from "@playwright/test";
import pg from "pg";
import { expectNoOverflow, newEmail, onboard, signUp } from "./helpers";

/** Base locale de test, jamais une base en ligne. */
async function makeAdmin(email: string) {
  const db = new pg.Client({ connectionString: "postgresql://postgres:postgres@127.0.0.1:54322/postgres" });
  await db.connect();
  await db.query("insert into public.user_roles (user_id, role) select id, 'admin' from auth.users where email = $1", [email]);
  await db.end();
}

test("envoyer un avis, que seule l'administration peut lire", async ({ page, browser }) => {
  await signUp(page, newEmail());
  await onboard(page, "Nora");
  await page.goto("/grammar");
  await page.getByRole("button", { name: "Donner mon avis" }).click();
  const dialog = page.getByRole("dialog", { name: "Donner mon avis" });
  await dialog.getByRole("button", { name: "Envoyer" }).click();
  await expect(dialog.getByText("Choisis un sujet.")).toBeVisible();
  await expect(dialog.getByText("Écris ton avis.")).toBeVisible();

  const message = `Le bouton est trop petit ${Date.now()}-${Math.random()}`;
  await dialog.getByText("Une idée", { exact: true }).click();
  await dialog.getByLabel("Ton avis").fill(message);
  await expectNoOverflow(page);
  // Une coupure de connexion ne fait pas perdre le texte.
  await page.context().setOffline(true);
  await dialog.getByRole("button", { name: "Envoyer" }).click();
  await expect(dialog.getByText("Vérifie ta connexion et réessaie")).toBeVisible();
  await expect(dialog.getByLabel("Ton avis")).toHaveValue(message);
  await page.context().setOffline(false);
  await dialog.getByRole("button", { name: "Envoyer" }).click();
  await expect(dialog.getByText("Merci ! Ton avis est bien envoyé.")).toBeVisible();
  await dialog.getByRole("button", { name: "Fermer" }).click();
  await expect(dialog).toBeHidden();

  // Le formulaire suivant repart vide.
  await page.getByRole("button", { name: "Donner mon avis" }).click();
  await expect(dialog.getByLabel("Ton avis")).toHaveValue("");
  await dialog.getByRole("button", { name: "Annuler" }).click();

  await page.goto("/feedback");
  await expect(page.getByText(message)).toBeHidden();
  await page.goto("/profile");
  await expect(page.getByRole("link", { name: "Lire les avis reçus" })).toBeHidden();

  const context = await browser.newContext();
  const adminPage = await context.newPage();
  const adminEmail = newEmail();
  await signUp(adminPage, adminEmail);
  await onboard(adminPage, "Gérant");
  await makeAdmin(adminEmail);
  await adminPage.goto("/profile");
  await adminPage.getByRole("link", { name: "Lire les avis reçus" }).click();
  const received = adminPage.getByRole("listitem").filter({ hasText: message });
  await expect(received).toContainText("Nora");
  await expect(received).toContainText("/grammar");
  await expectNoOverflow(adminPage);
  await context.close();
});
