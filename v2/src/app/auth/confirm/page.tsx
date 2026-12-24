import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { AuthCard } from "@/modules/auth/auth-card";
import { ConfirmLink, type LinkType } from "@/modules/auth/confirm-link";

export const metadata: Metadata = {
  title: "Confirmation",
  // Le jeton est dans l'adresse : il ne doit pas être transmis à un autre site.
  referrer: "no-referrer",
};

const LINK_TYPES: LinkType[] = ["email", "email_change", "recovery"];

export default async function ConfirmPage({ searchParams }: PageProps<"/auth/confirm">) {
  const { token_hash: tokenHash, type: typeParam } = await searchParams;
  const type = LINK_TYPES.find((known) => known === typeParam);
  if (typeof tokenHash !== "string" || !type) {
    redirect("/login?link=invalid");
  }
  return (
    <AuthCard
      title={type === "recovery" ? "Nouveau mot de passe" : "Bienvenue !"}
      description="Plus qu'un geste pour continuer."
    >
      <ConfirmLink tokenHash={tokenHash} type={type} />
    </AuthCard>
  );
}
