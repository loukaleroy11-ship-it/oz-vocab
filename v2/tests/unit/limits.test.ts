import { expect, it } from "vitest";
import { NO_LIMITS, parseLimits } from "@/modules/limits/domain";

it("lit les limites gardées sur l'appareil, et ignore un contenu abîmé", () => {
  expect(parseLimits('{"cannotListen":true,"cannotSpeak":false}')).toEqual({ cannotListen: true, cannotSpeak: false });
  for (const text of [null, "{", "3", '{"cannotListen":"oui"}']) expect(parseLimits(text)).toEqual(NO_LIMITS);
});
