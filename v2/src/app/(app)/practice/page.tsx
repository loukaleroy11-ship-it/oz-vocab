import type { Metadata } from "next";
import { UPCOMING_SECTIONS } from "@/modules/roadmap/sections";
import { UpcomingPage } from "@/modules/roadmap/upcoming-page";

export const metadata: Metadata = { title: UPCOMING_SECTIONS.practice.title };

export default function Page() {
  return <UpcomingPage section="practice" />;
}
