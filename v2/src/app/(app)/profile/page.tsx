import type { Metadata } from "next";
import { Download, LogOut } from "lucide-react";
import Link from "next/link";
import { Button, buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { ChangePasswordForm, DeleteAccount } from "@/modules/auth/account-security";
import { signOut } from "@/modules/auth/actions";
import { getDashboard } from "@/modules/dashboard/queries";
import { isAdmin } from "@/modules/feedback/queries";
import { GoalsForm } from "@/modules/goals/goals-form";
import { getGoals } from "@/modules/goals/queries";
import { LimitsForm } from "@/modules/limits/limits-form";
import { PreferencesForm, ProfileForm } from "@/modules/profile/profile-forms";
import { EndTrial } from "@/modules/trial/end-trial";
import { getAccount } from "@/modules/profile/queries";

export const metadata: Metadata = { title: "Profil" };

export default async function ProfilePage() {
  const [account, targets, { stats }, admin] = await Promise.all([
    getAccount(),
    getGoals(),
    getDashboard(),
    isAdmin(),
  ]);
  return (
    <>
      <PageHeader title="Profil" description={account.isTrial ? "Essai sans compte" : account.email} />
      <div className="space-y-6">
        {admin && (
          <Panel title="Administration" description="Les avis envoyés par les personnes qui testent le site.">
            <Link href="/feedback" className={buttonClass("secondary")}>
              Lire les avis reçus
            </Link>
          </Panel>
        )}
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
        <Panel
          title="Écouter et parler"
          description="Sans son ou sans micro, les exercices s'adaptent. Ce choix est gardé sur cet appareil."
        >
          <LimitsForm user={account.id} />
        </Panel>
        {!account.isTrial && (
          <Panel title="Mot de passe">
            <ChangePasswordForm email={account.email} />
          </Panel>
        )}
        <Panel
          title="Mes données"
          description={`Télécharge tout ce qu'Oz Vocab a enregistré sur toi, ou efface ${account.isTrial ? "ton essai" : "ton compte"}.`}
        >
          <div className="space-y-5">
            <a href="/api/account/export" download className={buttonClass("secondary")}>
              <Download aria-hidden className="size-5" />
              Télécharger mes données
            </a>
            {account.isTrial ? <EndTrial /> : <DeleteAccount email={account.email} />}
          </div>
        </Panel>
        {/* Se déconnecter d'un essai le rendrait introuvable : on propose de l'effacer, plus haut. */}
        {!account.isTrial && (
          <form action={signOut}>
            <Button type="submit" variant="secondary">
              <LogOut aria-hidden className="size-5" />
              Se déconnecter
            </Button>
          </form>
        )}
      </div>
    </>
  );
}
