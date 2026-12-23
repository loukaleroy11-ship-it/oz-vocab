import type { Metadata } from "next";
import { Download, LogOut } from "lucide-react";
import { Button, buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { ChangePasswordForm, DeleteAccount } from "@/modules/auth/account-security";
import { signOut } from "@/modules/auth/actions";
import { getDashboard } from "@/modules/dashboard/queries";
import { GoalsForm } from "@/modules/goals/goals-form";
import { getGoals } from "@/modules/goals/queries";
import { PreferencesForm, ProfileForm } from "@/modules/profile/profile-forms";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Profil" };

export default async function ProfilePage() {
  const [account, targets, { stats }] = await Promise.all([getAccount(), getGoals(), getDashboard()]);
  return (
    <>
      <PageHeader title="Profil" description={account.email} />
      <div className="space-y-6">
        <Panel title="Mes objectifs quotidiens">
          <GoalsForm
            targets={targets}
            dailyMinutes={account.dailyMinutes}
            wordsDue={stats.words_due}
          />
        </Panel>
        <Panel title="À propos de moi">
          <ProfileForm account={account} />
        </Panel>
        <Panel title="Préférences">
          <PreferencesForm account={account} />
        </Panel>
        <Panel title="Mot de passe">
          <ChangePasswordForm email={account.email} />
        </Panel>
        <Panel
          title="Mes données"
          description="Télécharge tout ce qu'Oz Vocab a enregistré sur toi, ou efface ton compte."
        >
          <div className="space-y-5">
            <a href="/api/account/export" download className={buttonClass("secondary")}>
              <Download aria-hidden className="size-5" />
              Télécharger mes données
            </a>
            <DeleteAccount email={account.email} />
          </div>
        </Panel>
        <form action={signOut}>
          <Button type="submit" variant="secondary">
            <LogOut aria-hidden className="size-5" />
            Se déconnecter
          </Button>
        </form>
      </div>
    </>
  );
}
