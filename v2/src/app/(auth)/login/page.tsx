import type { Metadata } from "next";
import { safeNextPath } from "@/lib/routes";
import { Notice } from "@/components/ui/notice";
import { AuthCard, TextLink } from "@/modules/auth/auth-card";
import { LoginForm } from "@/modules/auth/login-form";

export const metadata: Metadata = { title: "Connexion" };

export default async function LoginPage({ searchParams }: PageProps<"/login">) {
  const { next, link } = await searchParams;
  return (
    <AuthCard
      title="Content de te revoir"
      footer={
        <>
          Pas encore de compte ? <TextLink href="/signup">Créer un compte</TextLink>
        </>
      }
    >
      {link === "invalid" && (
        <div className="mb-5">
          <Notice tone="error">
            Ce lien n&apos;est plus valable. Connecte-toi, ou demande un nouveau lien.
          </Notice>
        </div>
      )}
      <LoginForm next={safeNextPath(typeof next === "string" ? next : null)} />
    </AuthCard>
  );
}
