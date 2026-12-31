import type { Metadata } from "next";
import { getSessionUser } from "@/lib/session";
import { AuthCard, TextLink } from "@/modules/auth/auth-card";
import { SignupForm } from "@/modules/auth/signup-form";

export const metadata: Metadata = { title: "Créer un compte" };

export default async function SignupPage() {
  const isTrial = (await getSessionUser())?.isTrial ?? false;
  return (
    <AuthCard
      title={isTrial ? "Garde ta progression" : "Crée ton compte"}
      description={
        isTrial
          ? "Ajoute un e-mail et un mot de passe : tout ce que tu as fait pendant l'essai reste dans ton compte."
          : "Ta progression te suivra sur ton téléphone et ton ordinateur."
      }
      footer={
        <>
          Déjà inscrit ? <TextLink href="/login">Se connecter</TextLink>
        </>
      }
    >
      <SignupForm isTrial={isTrial} />
    </AuthCard>
  );
}
