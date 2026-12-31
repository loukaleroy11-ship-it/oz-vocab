import { defineConfig, devices } from "@playwright/test";

/** Un faux micro, déjà autorisé, pour les exercices oraux. */
const fakeMicrophone = {
  launchOptions: { args: ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream"] },
};

const baseURL = "http://localhost:3000";

export default defineConfig({
  testDir: "tests/e2e",
  fullyParallel: true,
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  workers: process.env.CI ? 2 : 3,
  reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
  use: { baseURL, locale: "fr-FR", trace: "retain-on-failure" },
  projects: [
    { name: "ordinateur", use: { ...devices["Desktop Chrome"], ...fakeMicrophone } },
    { name: "tablette", use: { ...devices["Galaxy Tab S4"], ...fakeMicrophone } },
    { name: "android", use: { ...devices["Pixel 7"], ...fakeMicrophone } },
    // Moteur de Safari sur iPhone.
    { name: "iphone", use: { ...devices["iPhone 15"] } },
  ],
  webServer: {
    command: "npm run start",
    env: { OZ_DEMO: "oui" },
    url: `${baseURL}/login`,
    reuseExistingServer: !process.env.CI,
  },
});
