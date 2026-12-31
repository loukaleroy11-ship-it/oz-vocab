import Link from "next/link";
import { redirect } from "next/navigation";
import { Logo } from "@/components/ui/logo";
import { DemoBanner } from "@/modules/demo/banner";
import { isPreview } from "@/modules/demo/access";
import { FeedbackButton } from "@/modules/feedback/feedback-button";
import { MobileNav, SideNav } from "@/modules/navigation/app-nav";
import { getAccount } from "@/modules/profile/queries";
import { TrialBanner } from "@/modules/trial/trial-banner";
import { ThemeSync } from "@/modules/profile/theme-sync";

export default async function AppLayout({ children }: LayoutProps<"/">) {
  const account = await getAccount();
  if (!account.onboarded) redirect("/onboarding");
  return (
    <div className="lg:grid lg:grid-cols-[15rem_1fr]">
      <a
        href="#contenu"
        className="sr-only focus:not-sr-only focus:absolute focus:z-20 focus:m-3 focus:rounded-lg focus:bg-surface focus:p-3"
      >
        Aller au contenu
      </a>
      <ThemeSync theme={account.theme} />
      <aside className="sticky top-0 hidden h-dvh flex-col gap-8 overflow-y-auto border-r border-line p-5 lg:flex">
        <Link href="/dashboard" className="rounded-lg">
          <Logo />
        </Link>
        <SideNav />
        <FeedbackButton className="mt-auto" />
      </aside>
      <main
        id="contenu"
        className="mx-auto w-full max-w-5xl px-5 pt-8 pb-32 sm:px-8 lg:py-12"
      >
        {isPreview() ? <DemoBanner isDemo={account.isTrial} /> : account.isTrial && <TrialBanner />}
        {children}
        <FeedbackButton className="mt-12 lg:hidden" />
      </main>
      <MobileNav />
    </div>
  );
}
