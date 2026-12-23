import type { Metadata } from "next";
import { AuthCard, TextLink } from "@/modules/auth/auth-card";
import { SignupForm } from "@/modules/auth/signup-form";

export const metadata: Metadata = { title: "Créer un compte" };

export default function SignupPage() {
  return (
    <AuthCard
      title="Crée ton compte"
      description="Ta progression te suivra sur ton téléphone et ton ordinateur."
      footer={
        <>
          Déjà inscrit ? <TextLink href="/login">Se connecter</TextLink>
        </>
      }
    >
      <SignupForm />
    </AuthCard>
  );
}
