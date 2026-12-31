import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getAccount } from "@/modules/profile/queries";
import { getCurrentSession } from "@/modules/review/queries";
import { ReviewRunner } from "@/modules/review/session";

export const metadata: Metadata = { title: "Session de révision" };

export default async function ReviewSessionPage() {
  const [session, account] = await Promise.all([getCurrentSession(), getAccount()]);
  if (!session) redirect("/review");
  return <ReviewRunner key={session.id} session={session} accent={account.accent} user={account.id} />;
}
