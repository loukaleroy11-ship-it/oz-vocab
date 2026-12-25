import { TextLink } from "@/modules/auth/auth-card";

/** Rappelle, sur chaque page, que l'essai n'est gardé que sur cet appareil. */
export function TrialBanner() {
  return (
    <p className="mb-8 rounded-xl bg-primary-soft px-4 py-3 text-base">
      Tu essaies Oz Vocab sans compte : ta progression n&apos;est gardée que sur cet appareil.{" "}
      <TextLink href="/signup">Créer mon compte pour la garder</TextLink>
    </p>
  );
}
