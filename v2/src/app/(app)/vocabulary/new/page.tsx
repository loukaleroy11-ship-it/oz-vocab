import type { Metadata } from "next";
import { PageHeader } from "@/components/ui/page-header";
import { BackLink } from "@/components/ui/back-link";
import { PersonalWordForm } from "@/modules/vocabulary/personal-word-form";

export const metadata: Metadata = { title: "Ajouter un mot" };

export default function NewWordPage() {
  return (
    <div className="max-w-xl">
      <BackLink href="/vocabulary">Vocabulaire</BackLink>
      <PageHeader title="Ajouter un mot" description="Il rejoint ta liste et reste visible par toi seul." />
      <PersonalWordForm />
    </div>
  );
}
