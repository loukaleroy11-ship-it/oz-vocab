import type { Metadata } from "next";
import { AuthCard, TextLink } from "@/modules/auth/auth-card";
import { ForgotPasswordForm } from "@/modules/auth/forgot-password-form";

export const metadata: Metadata = { title: "Mot de passe oublié" };

export default function ForgotPasswordPage() {
  return (
    <AuthCard
      title="Mot de passe oublié"
      description="Indique ton adresse : on t'envoie un lien pour en choisir un nouveau."
      footer={<TextLink href="/login">Retour à la connexion</TextLink>}
    >
      <ForgotPasswordForm />
    </AuthCard>
  );
}
