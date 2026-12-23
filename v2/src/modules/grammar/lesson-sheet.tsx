import { Check, X } from "lucide-react";
import { Panel } from "@/components/ui/panel";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton } from "@/modules/vocabulary/listen";
import type { IrregularVerb, Lesson } from "./queries";

type Pair = Lesson["content"]["rules"][number];

export function LessonSheet({ lesson, accent }: { lesson: Lesson; accent: Accent }) {
  const { content } = lesson;
  const forms = [
    { title: "Affirmative", items: content.affirmative },
    { title: "Négative", items: content.negative },
    { title: "Interrogative", items: content.question },
  ].filter(({ items }) => items.length > 0);
  return (
    <>
      <section aria-label="L'essentiel" className="max-w-prose space-y-3">
        <p className="text-lg">{content.explanation_fr}</p>
        <p lang="en" className="text-muted">
          {content.explanation_en}
        </p>
      </section>
      {forms.length > 0 && (
        <Panel title="Construction">
          <div className="space-y-6">
            {forms.map(({ title, items }) => (
              <div key={title}>
                <h3 className="mb-2 font-semibold text-muted">{title}</h3>
                <Pairs items={items} />
              </div>
            ))}
          </div>
        </Panel>
      )}
      {content.uses.length > 0 && (
        <Panel title="Quand l'employer">
          <Pairs items={content.uses} />
        </Panel>
      )}
      {content.rules.length > 0 && (
        <Panel title={content.uses.length > 0 || forms.length > 0 ? "À savoir aussi" : "Les règles"}>
          <Pairs items={content.rules} />
        </Panel>
      )}
      {content.markers.length > 0 && (
        <Panel title="Mots qui l'annoncent">
          <ul lang="en" className="flex flex-wrap gap-2">
            {content.markers.map((marker) => (
              <li key={marker} className="rounded-lg bg-sunken px-3 py-1.5">
                {marker}
              </li>
            ))}
          </ul>
        </Panel>
      )}
      <Panel title="Exemples">
        <ul className="space-y-3">
          {content.examples.map(({ en, fr }) => (
            <li key={en} className="flex flex-wrap items-start gap-x-2 rounded-xl bg-primary-soft py-2 pr-4 pl-2">
              <ListenButton text={en} accent={accent} />
              <div className="min-w-0 flex-1 py-1.5">
                <p lang="en" className="font-semibold">
                  {en}
                </p>
                <p className="text-muted">{fr}</p>
              </div>
            </li>
          ))}
        </ul>
      </Panel>
      {content.mistakes.length > 0 && (
        <Panel title="Erreurs fréquentes">
          <ul className="space-y-6">
            {content.mistakes.map(({ wrong, right, why }) => (
              <li key={wrong} className="max-w-prose">
                <p className="flex gap-2">
                  <X aria-hidden className="mt-1 size-5 shrink-0 text-danger" />
                  <span className="sr-only">Faux :</span>
                  <span lang="en">{wrong}</span>
                </p>
                <p className="mt-1 flex gap-2 font-semibold">
                  <Check aria-hidden className="mt-1 size-5 shrink-0 text-primary" />
                  <span className="sr-only">Juste :</span>
                  <span lang="en">{right}</span>
                </p>
                <p className="mt-1 pl-7 text-muted">{why}</p>
              </li>
            ))}
          </ul>
        </Panel>
      )}
    </>
  );
}

function Pairs({ items }: { items: Pair[] }) {
  return (
    <ul className="space-y-4">
      {items.map(({ text, example }) => (
        <li key={`${text}${example}`} className="grid gap-x-6 gap-y-0.5 sm:grid-cols-2">
          <span>{text}</span>
          <span lang="en" className="font-semibold">
            {example}
          </span>
        </li>
      ))}
    </ul>
  );
}

export function VerbTable({ verbs, accent }: { verbs: IrregularVerb[]; accent: Accent }) {
  return (
    <Panel title="La liste">
      <div className="-mr-3 overflow-x-auto">
      <table className="w-full text-left text-base sm:text-lg">
        <thead className="text-base text-muted">
          <tr>
            <th scope="col" className="pb-2 font-normal">Verbe</th>
            <th scope="col" className="pb-2 font-normal">Prétérit</th>
            <th scope="col" className="pb-2 font-normal">Participe</th>
            <th scope="col"><span className="sr-only">Écouter</span></th>
          </tr>
        </thead>
        <tbody>
          {verbs.map((verb) => (
            <tr key={verb.base_form} className="border-t border-line align-top">
              <th scope="row" className="py-3 pr-1.5 font-normal">
                <span lang="en" className="font-semibold">{verb.base_form}</span>
                <span className="block text-muted">{verb.translation_fr}</span>
              </th>
              <td lang="en" className="py-3 pr-1.5">{verb.past_simple.join(", ")}</td>
              <td lang="en" className="py-3 pr-1.5">{verb.past_participle.join(", ")}</td>
              <td className="py-1.5">
                <ListenButton
                  text={`${verb.base_form}, ${verb.past_simple[0]}, ${verb.past_participle[0]}`}
                  accent={accent}
                />
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      </div>
    </Panel>
  );
}
