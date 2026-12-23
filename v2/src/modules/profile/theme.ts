import type { Theme } from "./options";

export const THEME_COOKIE = "oz-theme";
const ONE_YEAR = 60 * 60 * 24 * 365;

export const themeCookieOptions = {
  path: "/",
  maxAge: ONE_YEAR,
  sameSite: "lax",
} as const;

export const themeCookieString = (theme: Theme) =>
  `${THEME_COOKIE}=${theme}; path=/; max-age=${ONE_YEAR}; samesite=lax`;

export function parseTheme(value: string | undefined): Theme {
  return value === "light" || value === "dark" ? value : "system";
}
