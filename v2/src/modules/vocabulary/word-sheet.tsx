import { ChevronDown } from "lucide-react";
import type { ReactNode } from "react";
import { Panel } from "@/components/ui/panel";
import { ACCENT_LABELS, FREQUENCY_BANDS, type Accent } from "./domain";
import { ListenButton } from "./listen";
import type { Word } from "./queries";

type Sense = Word["vocabulary_senses"][number];

const ASSOCIATION_GROUPS = [
  { kind: "collocation", title: "Souvent employé avec" },
  { kind: "expression", title: "Expressions" },
  { kind: "synonym", title: "Synonymes" },
  { kind: "antonym", title: "Contraires" },
] as const;

export function SenseSheet({ sense, index, count, accent }: { sense: Sense; index: number; count: number; accent: Accent }) {
  const translations = [sense.translation_fr, ...sense.alternative_translations].join(", ");
  return (
    <Panel title={count > 1 ? `${index + 1}. ${translations}` : translations}>
      <div className="space-y-6">
        {sense.definition_en && (
          <p lang="en" className="max-w-prose text-lg">
            {sense.definition_en}
          </p>
        )}
        {sense.explanation_fr && <p className="max-w-prose">{sense.explanation_fr}</p>}

        {sense.vocabulary_examples.length > 0 && (
          <Block title={sense.vocabulary_examples.length > 1 ? "Exemples" : "Exemple"}>
            <ul className="space-y-3">
              {sense.vocabulary_examples.map((example) => (
                <li key={example.position} className="flex flex-wrap items-start gap-x-2 rounded-xl bg-primary-soft py-2 pr-4 pl-2">
                  <ListenButton text={example.text_en} accent={accent} />
                  <div className="min-w-0 flex-1 py-1.5">
                    <p lang="en" className="font-semibold">
                      {example.text_en}
                    </p>
                    <p className="text-muted">{example.text_fr}</p>
                  </div>
                </li>
              ))}
            </ul>
          </Block>
        )}

        {sense.usage_fr && <Block title="Comment l'utiliser">{sense.usage_fr}</Block>}
        {sense.grammar_fr && <Block title="Grammaire">{sense.grammar_fr}</Block>}
        {sense.common_mistakes_fr && <Block title="Erreur fréquente">{sense.common_mistakes_fr}</Block>}

        {ASSOCIATION_GROUPS.map(({ kind, title }) => {
          const items = sense.word_associations.filter((item) => item.kind === kind);
          if (items.length === 0) return null;
          return (
            <Block key={kind} title={title}>
              <ul className="space-y-1">
                {items.map((item) => (
                  <li key={item.text_en}>
                    <span lang="en" className="font-semibold">
                      {item.text_en}
                    </span>
                    {item.text_fr && <span className="text-muted"> : {item.text_fr}</span>}
                  </li>
                ))}
              </ul>
            </Block>
          );
        })}
        {sense.regions.length > 0 && (
          <Block title="Où l'entend-on ?">
            Surtout en anglais {sense.regions.map((region) => ACCENT_LABELS[region]).join(" et ")}.
          </Block>
        )}
      </div>
    </Panel>
  );
}

function Block({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="max-w-prose">
      <h3 className="mb-1 font-semibold text-muted">{title}</h3>
      {children}
    </div>
  );
}

const number = new Intl.NumberFormat("fr-FR", { maximumFractionDigits: 0 });

export function FrequencyFacts({ word, band }: { word: Word; band: (typeof FREQUENCY_BANDS)[number] | undefined }) {
  if (word.vocabulary_frequencies.length === 0) {
    return <p>Fréquence inconnue : aucune source libre ne la mesure pour les expressions.</p>;
  }
  return (
    <>
      {band && <p className="font-semibold">{band.label}</p>}
      <ul className="mt-1 space-y-1">
        {word.vocabulary_frequencies.map(({ rank, per_million, source }) => (
          <li key={source.name}>
            {source.name === "NGSL-Spoken" ? "À l'oral" : "Tous usages confondus"} : {rank}
            {rank === 1 ? "er" : "e"} mot anglais le plus fréquent
            {per_million !== null && `, environ ${number.format(per_million)} fois par million de mots`}.
          </li>
        ))}
      </ul>
    </>
  );
}

/** Provenance de chaque information, demandée aussi par les licences des sources. */
export function Sources({ word }: { word: Word }) {
  const all = [
    word.level_source,
    ...word.vocabulary_pronunciations.map((item) => item.source),
    ...word.vocabulary_frequencies.map((item) => item.source),
    ...word.vocabulary_senses.map((item) => item.source),
  ].filter((source) => source !== null);
  const unique = [...new Map(all.map((source) => [source.name, source])).values()];
  return (
    <details className="group rounded-2xl border border-line px-5 py-1">
      <summary className="flex min-h-12 items-center justify-between gap-4 font-semibold">
        Sources de cette fiche
        <ChevronDown aria-hidden className="size-5 text-muted transition-transform group-open:rotate-180" />
      </summary>
      <ul className="space-y-3 pt-1 pb-4">
        {unique.map((source) => (
          <li key={source.name}>
            {source.url ? (
              <a href={source.url} target="_blank" rel="noreferrer" className="font-semibold underline underline-offset-4">
                {source.name}
              </a>
            ) : (
              <span className="font-semibold">{source.name}</span>
            )}{" "}
            <span className="text-muted">
              {source.description} Licence : {source.license}.
            </span>
          </li>
        ))}
      </ul>
    </details>
  );
}
