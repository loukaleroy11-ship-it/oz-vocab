import Link from "next/link";
import { redirect } from "next/navigation";
import { Logo } from "@/components/ui/logo";
import { FeedbackButton } from "@/modules/feedback/feedback-button";
import { getAccount } from "@/modules/profile/queries";

/** Écran sans menu : le test se fait sans distraction, mais on peut le quitter. */
export default async function PlacementLayout({ children }: LayoutProps<"/placement">) {
  const account = await getAccount();
  if (!account.onboarded) redirect("/onboarding");
  return (
    <div className="mx-auto w-full max-w-2xl px-5 py-8">
      <header className="flex items-center justify-between gap-4">
        <Logo />
        <Link href="/dashboard" className="inline-flex min-h-11 items-center text-muted underline underline-offset-4 hover:text-ink">
          Aller à l&apos;accueil
        </Link>
      </header>
      <main className="mt-10">
        {children}
        <FeedbackButton className="mt-12" />
      </main>
    </div>
  );
}
