import type { Metadata } from "next";
import { requireUser } from "@/lib/session";
import { buildChallenge } from "@/modules/challenge/domain";
import { ChallengeRunner } from "@/modules/challenge/runner";
import { getDashboard } from "@/modules/dashboard/queries";
import { getGameWords } from "@/modules/games/queries";

export const metadata: Metadata = { title: "Défi du jour" };

export default async function ChallengePage() {
  const [user, words, { stats }] = await Promise.all([requireUser(), getGameWords(), getDashboard()]);
  return <ChallengeRunner user={user.id} today={stats.today} questions={buildChallenge(words, stats.today)} />;
}
