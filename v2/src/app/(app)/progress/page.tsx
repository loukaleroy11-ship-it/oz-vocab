import type { Metadata } from "next";
import { PageHeader } from "@/components/ui/page-header";
import { Panel } from "@/components/ui/panel";
import { BadgeList } from "@/modules/badges/badge-list";
import { MarkBadgesSeen } from "@/modules/badges/new-badges";
import { getBadges } from "@/modules/badges/queries";
import { getAccount } from "@/modules/profile/queries";
import { UpcomingNotice } from "@/modules/roadmap/upcoming-page";

export const metadata: Metadata = { title: "Progrès" };

export default async function ProgressPage() {
  const [account, badges] = await Promise.all([getAccount(), getBadges()]);
  const earned = badges.filter(({ isEarned }) => isEarned);
  const waiting = badges.filter(({ isEarned }) => !isEarned);
  return (
    <>
      <PageHeader title="Progrès" description="Tes badges viennent de tes vrais résultats, et ne se perdent pas." />
      <MarkBadgesSeen user={account.id} codes={earned.map(({ code }) => code).join(",")} />
      <div className="space-y-6">
        <Panel title={`Badges gagnés : ${earned.length} sur ${badges.length}`}>
          {earned.length > 0 ? <BadgeList badges={earned} /> : <p>Ta première leçon te rapprochera du premier.</p>}
        </Panel>
        {waiting.length > 0 && (
          <Panel title="À gagner">
            <BadgeList badges={waiting} />
          </Panel>
        )}
        <UpcomingNotice section="progress" title="Bientôt sur cette page" subject="La suite" />
      </div>
    </>
  );
}
