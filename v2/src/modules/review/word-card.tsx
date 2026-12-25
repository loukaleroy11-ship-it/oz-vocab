import Link from "next/link";
import type { Accent } from "@/modules/vocabulary/domain";
import { describeWord } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import type { ReviewItem } from "./domain";

/** L'essentiel d'une fiche, montré à la découverte d'un mot et après chaque réponse. */
export function WordCard({ item, accent }: { item: ReviewItem; accent: Accent }) {
  const pronunciation = item.pronunciations.find((entry) => entry.accent === accent) ?? item.pronunciations[0];
  const [example] = item.examples;
  return (
    <div className="space-y-5 rounded-2xl border border-line bg-surface p-5 sm:p-6">
      <div className="flex flex-wrap items-start gap-x-3">
        <div className="min-w-0 flex-1">
          <p lang="en" className="font-display text-3xl font-bold wrap-break-word">
            {item.lemma}
          </p>
          <p className="text-muted">
            {describeWord(item.kind, item.word_class)}
            {pronunciation && <span lang="en-fonipa"> · /{pronunciation.ipa}/</span>}
          </p>
        </div>
        <ListenButton text={item.lemma} accent={accent} />
      </div>
      <p className="text-xl font-semibold">{[item.translation, ...item.alternatives].join(", ")}</p>
      {item.definition && (
        <p lang="en" className="max-w-prose">
          {item.definition}
        </p>
      )}
      {item.explanation && <p className="max-w-prose text-muted">{item.explanation}</p>}
      {example && (
        <div className="flex flex-wrap items-start gap-x-2 rounded-xl bg-primary-soft py-2 pr-4 pl-2">
          <ListenButton text={example.en} accent={accent} />
          <div className="min-w-0 flex-1 py-1.5">
            <p lang="en" className="font-semibold">
              {example.en}
            </p>
            <p className="text-muted">{example.fr}</p>
          </div>
        </div>
      )}
      <Link
        href={`/vocabulary/${item.word_id}`}
        className="inline-flex min-h-11 items-center font-semibold text-primary underline underline-offset-4 hover:text-primary-hover"
      >
        Ouvrir la fiche complète
      </Link>
    </div>
  );
}
