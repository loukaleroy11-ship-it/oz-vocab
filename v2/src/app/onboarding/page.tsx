import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { Logo } from "@/components/ui/logo";
import { PageHeader } from "@/components/ui/page-header";
import { OnboardingForm } from "@/modules/profile/onboarding-form";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Bienvenue" };

export default async function OnboardingPage() {
  const account = await getAccount();
  if (account.onboarded) redirect("/dashboard");
  return (
    <div className="mx-auto w-full max-w-2xl px-5 py-8">
      <Logo />
      <main className="mt-10">
        <PageHeader
          title="Faisons connaissance"
          description="Une minute pour adapter ton parcours. Tu pourras tout changer dans ton profil."
        />
        <OnboardingForm account={account} />
      </main>
    </div>
  );
}
