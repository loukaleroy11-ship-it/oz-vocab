"use client";

import { useSyncExternalStore } from "react";

const noSubscription = () => () => {};
const deviceTimezone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;

/** Transmet le fuseau de l'appareil : il fixe le début des journées et des séries. */
export function TimezoneField({ fallback }: { fallback: string }) {
  const timezone = useSyncExternalStore(noSubscription, deviceTimezone, () => fallback);
  return <input type="hidden" name="timezone" value={timezone || fallback} />;
}
