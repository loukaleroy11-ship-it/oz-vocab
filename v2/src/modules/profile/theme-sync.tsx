"use client";

import { useEffect } from "react";
import type { Theme } from "./options";
import { themeCookieString } from "./theme";

/** Applique sur cet appareil le thème enregistré dans le compte. */
export function ThemeSync({ theme }: { theme: Theme }) {
  useEffect(() => {
    document.documentElement.dataset.theme = theme;
    document.cookie = themeCookieString(theme);
  }, [theme]);
  return null;
}
