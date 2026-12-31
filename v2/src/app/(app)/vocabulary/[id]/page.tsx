import type { Metadata } from "next";
import { ArrowRight, Pencil } from "lucide-react";
import Link from "next/link";
import { BackLink } from "@/components/ui/back-link";
import { buttonClass } from "@/components/ui/button";
import { Panel } from "@/components/ui/panel";
import { getAccount } from "@/modules/profile/queries";
import { describeReviewDate } from "@/modules/review/domain";
import { getNextReview } from "@/modules/review/queries";
import { describeWord, frequencyBand, REGISTERS, type Accent } from "@/modules/vocabulary/domain";
import { FollowButton } from "@/modules/vocabulary/follow-button";
import { Pronunciation } from "@/modules/vocabulary/listen";
import { getNextWord, getWord } from "@/modules/vocabulary/queries";
import { FrequencyFacts, SenseSheet, Sources } from "@/modules/vocabulary/word-sheet";

export async function generateMetadata({ params }: PageProps<"/vocabulary/[id]">): Promise<Metadata> {
  return { title: (await getWord((await params).id)).lemma };
}

export default async function WordPage({ params }: PageProps<"/vocabulary/[id]">) {
  const [word, account] = await Promise.all([getWord((await params).id), getAccount()]);
  const next = word.learning_rank === null ? null : await getNextWord(word.learning_rank);

  const nextReview = word.isFollowed ? await getNextReview(word.id) : null;

  // L'accent préféré de l'utilisateur d'abord.
  const accents: Accent[] = ["en-GB", "en-US", "en-AU"];
  accents.sort((a, b) => Number(b === account.accent) - Number(a === account.accent));
  const pronunciations = accents.map((accent) => {
    const known = word.vocabulary_pronunciations.find((item) => item.accent === accent);
    return { accent, text: word.lemma, ipa: known?.ipa ?? null };
  });
  const american = word.vocabulary_pronunciations.find(({ accent }) => accent === "en-US")?.spelling;
  const general = word.vocabulary_frequencies.find(({ source }) => source.name === "wordfreq");
  const facts = [
    describeWord(word.kind, word.word_class),
    word.cefr_level && `Niveau ${word.cefr_level}`,
    word.register !== "neutral" && REGISTERS[word.register],
    word.isPersonal && "Ajouté par toi",
  ].filter(Boolean);

  return (
    <>
      <BackLink href="/vocabulary">Vocabulaire</BackLink>
      <header className="mb-6">
        <h1 lang="en" className="text-4xl font-bold tracking-tight wrap-break-word sm:text-5xl">
          {word.lemma}
        </h1>
        <p className="mt-2 text-muted">{facts.join(" · ")}</p>
        {american && (
          <p className="mt-1">
            S&apos;écrit <span lang="en-US" className="font-semibold">{american}</span> en anglais américain.
          </p>
        )}
      </header>
      <div className="space-y-6">
        <Pronunciation items={pronunciations} />
        <div className="flex flex-wrap items-start gap-3">
          <FollowButton id={word.id} isFollowed={word.isFollowed} isKnown={word.isKnown} />
          {word.isPersonal && (
            <Link href={`/vocabulary/${word.id}/edit`} className={buttonClass("secondary")}>
              <Pencil aria-hidden className="size-5" />
              Modifier
            </Link>
          )}
        </div>
        {word.isFollowed && (
          <p>
            {nextReview
              ? `Prochaine révision : ${describeReviewDate(nextReview, account.timezone)}.`
              : "Ce mot sera au programme d'une prochaine session de révision."}
          </p>
        )}
        {word.vocabulary_senses.map((sense, index) => (
          <SenseSheet
            key={sense.id}
            sense={sense}
            index={index}
            count={word.vocabulary_senses.length}
            accent={account.accent}
          />
        ))}
        {!word.isPersonal && (
          <>
            <Panel title="Fréquence">
              <FrequencyFacts word={word} band={frequencyBand(general?.per_million ?? null)} />
            </Panel>
            <Sources word={word} />
          </>
        )}
        {next && (
          <Link href={`/vocabulary/${next.id}`} className={buttonClass("secondary")}>
            Mot suivant : <span lang="en">{next.lemma}</span>
            <ArrowRight aria-hidden className="size-5" />
          </Link>
        )}
      </div>
    </>
  );
}
