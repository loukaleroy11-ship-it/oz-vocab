import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { BackLink } from "@/components/ui/back-link";
import { PageHeader } from "@/components/ui/page-header";
import { DeletePersonalWord, PersonalWordForm } from "@/modules/vocabulary/personal-word-form";
import { getWord } from "@/modules/vocabulary/queries";

export const metadata: Metadata = { title: "Modifier un mot" };

export default async function EditWordPage({ params }: PageProps<"/vocabulary/[id]/edit">) {
  const word = await getWord((await params).id);
  if (!word.isPersonal) notFound();
  const sense = word.vocabulary_senses[0];
  const example = sense?.vocabulary_examples[0];
  return (
    <div className="max-w-xl">
      <BackLink href={`/vocabulary/${word.id}`}>{word.lemma}</BackLink>
      <PageHeader title="Modifier le mot" />
      <PersonalWordForm
        word={{
          id: word.id,
          lemma: word.lemma,
          wordClass: word.word_class,
          translation: [sense?.translation_fr, ...(sense?.alternative_translations ?? [])].filter(Boolean).join(" ; "),
          definition: sense?.definition_en ?? "",
          note: sense?.explanation_fr ?? "",
          exampleEn: example?.text_en ?? "",
          exampleFr: example?.text_fr ?? "",
        }}
      />
      <div className="mt-10 border-t border-line pt-6">
        <DeletePersonalWord id={word.id} />
      </div>
    </div>
  );
}
