import pg from "pg";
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
  await page.getByRole("button", { name: "Commencer la leçon" }).click();
  await page.waitForURL("/review/session");

  const known = new Map<string, string>();
  let mastered = "";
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
      await expect(page.getByRole("button", { name: /difficultés/ })).toHaveCount(0);
      if (done === 1) mastered = word;
      await page.getByRole("button", { name: done === 1 ? "Mot déjà acquis ne revient plus" : "Je connais dans 2 jours" }).click();
    }
  }

  await page.waitForURL(/\/review\/[0-9a-f-]{36}$/);
  await expect(page.getByRole("heading", { name: "Session terminée" })).toBeVisible();
  await expect(page.getByText("9 sur 10")).toBeVisible();
  await expect(page.getByRole("heading", { name: "À retravailler" })).toBeVisible();
  await expectNoOverflow(page);

  await expect(page.getByRole("region", { name: "Mots acquis" }).getByRole("link")).toHaveText([mastered]);

  await page.goto("/dashboard");
  await expect(page.getByText("1 / 1")).toBeVisible();
  const acquired = page.getByRole("region", { name: "Mes mots" }).getByText("Acquis").locator("..");
  await expect(acquired).toContainText("1");

  // Un mot déclaré acquis se retrouve dans sa liste, et peut revenir en révision.
  await page.goto("/vocabulary?liste=acquis");
  await page.getByRole("main").getByRole("link", { name: new RegExp(`^${mastered}\\b`) }).click();
  await expect(page.getByText("Mot acquis, il ne revient plus")).toBeVisible();
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Le réviser à nouveau" }).click();
  await expect(page.getByText("Dans ta liste")).toBeVisible();
  await page.goto("/vocabulary?liste=acquis");
  await expect(page.getByRole("main").getByRole("link", { name: new RegExp(`^${mastered}\\b`) })).toHaveCount(0);
  await page.goto("/review");
  await expect(page.getByRole("heading", { name: "Les sept prochains jours" })).toBeVisible();
});

test("un mot oublié est repris en fin de session", async ({ page }) => {
  await signUp(page, newEmail());
  await onboard(page, "Hugo");
  await page.goto("/review");
  await page.getByRole("button", { name: "Commencer la leçon" }).click();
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
  await expect(page.getByText("Ces exercices ne changent pas tes dates. Prochaine révision demain.")).toBeVisible();
});

test("sans pouvoir écouter, les questions passent à l'écrit", async ({ page }) => {
  const email = newEmail();
  await signUp(page, email);
  await onboard(page, "Lina");
  await page.goto("/review");
  await page.getByRole("button", { name: "Commencer la leçon" }).click();
  await page.waitForURL("/review/session");
  // Des mots déjà connus, à l'étape où l'exercice est une écoute.
  const db = new pg.Client({ connectionString: "postgresql://postgres:postgres@127.0.0.1:54322/postgres" });
  await db.connect();
  await db.query(
    `insert into public.review_schedule
       (user_vocabulary_id, user_id, phase, initial_step, stability, difficulty, repetitions, due_at, last_reviewed_at, algorithm)
     select v.id, v.user_id, 'adaptive', 3, 30, 5, 0, now(), now() - interval '30 days', 'test'
     from public.user_vocabulary v join auth.users u on u.id = v.user_id where u.email = $1
     on conflict (user_vocabulary_id) do update
       set phase = 'adaptive', initial_step = 3, stability = 30, difficulty = 5, repetitions = 0, last_reviewed_at = now() - interval '30 days'`,
    [email],
  );
  await page.reload();
  await expect(title(page)).toHaveText("Écoute, puis choisis le sens.");
  await expectNoOverflow(page);
  await page.getByRole("button", { name: "Je ne peux pas écouter" }).click();
  await expect(title(page)).toHaveText("Que veut dire ce mot ?");
  await expect(progress(page)).toHaveAttribute("value", "0");
  await expectNoOverflow(page);

  // Le choix est gardé pour les questions suivantes et après un rechargement.
  await page.getByRole("button", { name: "Je ne sais pas" }).click();
  await page.getByRole("button", { name: /Je ne connais pas/ }).click();
  await expect(progress(page)).toHaveAttribute("value", "1");
  await expect(title(page)).toHaveText("Que veut dire ce mot ?");
  await page.goto("/profile");
  const cannotListen = page.getByRole("checkbox", { name: "Je ne peux pas écouter" });
  await expect(cannotListen).toBeChecked();
  await page.getByRole("checkbox", { name: "Je ne peux pas parler" }).check();
  await expectNoOverflow(page);
  await page.reload();
  await expect(page.getByRole("checkbox", { name: "Je ne peux pas parler" })).toBeChecked();
  await page.goto("/review/session");
  await expect(title(page)).toHaveText("Que veut dire ce mot ?");
  await page.getByRole("button", { name: "Remettre l'écoute" }).click();
  await expect(title(page)).toHaveText("Écoute, puis choisis le sens.");

  const { rows } = await db.query(
    `select h.exercise_type from public.review_history h join auth.users u on u.id = h.user_id where u.email = $1`,
    [email],
  );
  await db.end();
  expect(rows).toEqual([{ exercise_type: "choose_translation" }]);
});
