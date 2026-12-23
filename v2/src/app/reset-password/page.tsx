import type { Metadata } from "next";
import { requireUser } from "@/lib/session";
import { AuthCard } from "@/modules/auth/auth-card";
import { ResetPasswordForm } from "@/modules/auth/reset-password-form";

export const metadata: Metadata = { title: "Nouveau mot de passe" };

export default async function ResetPasswordPage() {
  const user = await requireUser();
  return (
    <AuthCard title="Nouveau mot de passe" description={`Pour le compte ${user.email}`}>
      <ResetPasswordForm />
    </AuthCard>
  );
}
