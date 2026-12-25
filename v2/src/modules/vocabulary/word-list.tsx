import { Check, ChevronRight } from "lucide-react";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { cn } from "@/lib/cn";
import { catalogHref, describeWord, WORD_LISTS, type CatalogFilters } from "./domain";
import { PAGE_SIZE, type CatalogWord } from "./queries";

export function ListTabs({ filters }: { filters: CatalogFilters }) {
  return (
    <nav aria-label="Listes de mots" className="flex gap-1 rounded-xl bg-sunken p-1">
      {WORD_LISTS.map(({ value, label }) => (
        <Link
          key={value}
          href={catalogHref({ list: value })}
          aria-current={filters.list === value ? "page" : undefined}
          className="flex min-h-11 flex-1 items-center justify-center rounded-lg px-2 text-center leading-tight text-muted hover:text-ink aria-[current=page]:bg-surface aria-[current=page]:font-semibold aria-[current=page]:text-ink"
        >
          {label}
        </Link>
      ))}
    </nav>
  );
}

export function WordList({ words }: { words: CatalogWord[] }) {
  return (
    <ul className="divide-y divide-line rounded-2xl border border-line bg-surface">
      {words.map((word) => (
        <li key={word.id} className="first:*:rounded-t-2xl last:*:rounded-b-2xl">
          <Link
            href={`/vocabulary/${word.id}`}
            className="grid min-h-16 grid-cols-[1fr_auto_auto] items-center gap-x-4 px-4 py-3 hover:bg-sunken sm:grid-cols-[minmax(8rem,1fr)_2fr_auto_auto] sm:px-5"
          >
            <span className="min-w-0">
              <span lang="en" className="block font-semibold wrap-break-word">
                {word.lemma}
              </span>
              <span className="block text-base text-muted">{describeWord(word.kind, word.word_class)}</span>
            </span>
            <span className="row-start-2 min-w-0 wrap-break-word sm:row-start-auto">{word.translation_fr}</span>
            <span className="text-right text-base text-muted">
              {(word.learning_status === "learning" || word.learning_status === "acquired") && (
                <span className="inline-flex items-center gap-1.5 text-ink">
                  <Check aria-hidden className="size-4 text-primary" />
                  <span className="sr-only sm:not-sr-only">
                    {word.learning_status === "learning" ? "En cours" : "Acquis"}
                  </span>
                </span>
              )}{" "}
              <span className={cn(word.cefr_level && "font-semibold")}>{word.cefr_level ?? "Perso"}</span>
            </span>
            <ChevronRight aria-hidden className="size-5 text-muted" />
          </Link>
        </li>
      ))}
    </ul>
  );
}

export function Pagination({ filters, total }: { filters: CatalogFilters; total: number }) {
  const pages = Math.ceil(total / PAGE_SIZE);
  if (pages < 2) return null;
  return (
    <nav aria-label="Pages" className="mt-6 flex items-center justify-between gap-4">
      {filters.page > 1 ? (
        <Link href={catalogHref({ ...filters, page: filters.page - 1 })} className={buttonClass("secondary")}>
          Précédent
        </Link>
      ) : (
        <span />
      )}
      <span className="text-muted tabular-nums">
        Page {filters.page} sur {pages}
      </span>
      {filters.page < pages ? (
        <Link href={catalogHref({ ...filters, page: filters.page + 1 })} className={buttonClass("secondary")}>
          Suivant
        </Link>
      ) : (
        <span />
      )}
    </nav>
  );
}
