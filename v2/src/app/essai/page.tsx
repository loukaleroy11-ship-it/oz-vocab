import type { Metadata } from "next";
import { notFound, redirect } from "next/navigation";
import { Logo } from "@/components/ui/logo";
import { getSessionUser } from "@/lib/session";
import { safeNextPath } from "@/lib/routes";
import { isDemoOpen } from "@/modules/demo/access";
import { DemoOpener } from "@/modules/demo/opener";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Démonstration" };

/** Ouvre la version d'essai sans inscription. Une démonstration déjà commencée reprend, sauf avec « neuf ». « vers » choisit la page d'arrivée. */
export default async function DemoPage({ searchParams }: PageProps<"/essai">) {
  if (!isDemoOpen()) notFound();
  const { neuf, vers } = await searchParams;
  const destination = safeNextPath(typeof vers === "string" ? vers : null);
  if (!neuf && (await getSessionUser())?.isTrial && (await getAccount()).onboarded) redirect(destination);
  return (
    <main className="mx-auto w-full max-w-2xl space-y-10 px-5 py-8">
      <Logo />
      <DemoOpener destination={destination} />
    </main>
  );
}
