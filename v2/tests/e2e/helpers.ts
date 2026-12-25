import { randomUUID } from "node:crypto";
import { expect, type APIRequestContext, type Page } from "@playwright/test";

/** Boîte mail de test fournie par Supabase en local (Mailpit). */
const MAILBOX = "http://127.0.0.1:54324/api/v1";

export const PASSWORD = "une phrase de test";
export const newEmail = () => `test-${randomUUID()}@example.com`;

export async function readLink(request: APIRequestContext, email: string, type: "email" | "email_change" | "recovery") {
  let link = "";
  await expect
    .poll(
      async () => {
        const search = await request.get(`${MAILBOX}/search`, { params: { query: `to:${email}` } });
        for (const { ID } of (await search.json()).messages) {
          const { HTML } = await (await request.get(`${MAILBOX}/message/${ID}`)).json();
          const href = /href="([^"]*\/auth\/confirm[^"]*)"/.exec(HTML)?.[1].replaceAll("&amp;", "&");
          if (href?.endsWith(`type=${type}`)) link = href;
        }
        return link;
      },
      { timeout: 15_000 },
    )
    .not.toBe("");
  return link;
}

/** Crée un compte par l'interface, jusqu'à l'écran d'accueil. */
export async function signUp(page: Page, email: string) {
  await page.goto("/signup");
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Mot de passe", { exact: true }).fill(PASSWORD);
  await page.getByRole("button", { name: "Créer mon compte" }).click();
  await expect(page.getByText("Ouvre ta boîte mail")).toBeVisible();
  await page.goto(await readLink(page.request, email, "email"));
  await page.getByRole("button", { name: "Activer mon compte" }).click();
  await page.waitForURL("/onboarding");
}

export async function onboard(page: Page, name: string) {
  await page.getByLabel("Comment veux-tu qu'on t'appelle ?").fill(name);
  await page.getByText("Voyager", { exact: true }).click();
  await page.getByText("30 min", { exact: true }).click();
  await page.getByRole("button", { name: "Commencer" }).click();
  await page.waitForURL("/placement");
  await page.getByRole("link", { name: "Plus tard" }).click();
  await page.waitForURL("/dashboard");
}

export async function logIn(page: Page, email: string, password = PASSWORD) {
  await page.goto("/login");
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Mot de passe", { exact: true }).fill(password);
  await page.getByRole("button", { name: "Se connecter" }).click();
}

export async function expectNoOverflow(page: Page) {
  const overflow = await page.evaluate(
    () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
  );
  expect(overflow, `débordement horizontal sur ${page.url()}`).toBeLessThanOrEqual(0);
}
