import type { Metadata } from "next";
import { Plus } from "lucide-react";
import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { CatalogFilters } from "@/modules/vocabulary/catalog-filters";
import { catalogHref, parseFilters, type CatalogFilters as Filters } from "@/modules/vocabulary/domain";
import { getCatalog } from "@/modules/vocabulary/queries";
import { ListTabs, Pagination, WordList } from "@/modules/vocabulary/word-list";

export const metadata: Metadata = { title: "Vocabulaire" };

export default async function VocabularyPage({ searchParams }: PageProps<"/vocabulary">) {
  const filters = parseFilters(await searchParams);
  const { words, total } = await getCatalog(filters);
  return (
    <>
      <div className="flex flex-wrap items-start justify-between gap-x-6">
        <PageHeader title="Vocabulaire" description="Les mots les plus utiles d'abord, niveau par niveau." />
        <Link href="/vocabulary/new" className={buttonClass("secondary", "mb-8")}>
          <Plus aria-hidden className="size-5" />
          Ajouter un mot
        </Link>
      </div>
      <div className="space-y-6">
        <ListTabs filters={filters} />
        {/* La clé remet les champs à jour quand les filtres changent par un lien. */}
        <CatalogFilters key={catalogHref({ ...filters, page: 1 })} filters={filters} />
        <section aria-label="Résultats">
          <p role="status" className="mb-3 text-muted">
            {total === 0 ? "Aucun mot" : total === 1 ? "1 mot" : `${total} mots`}
          </p>
          {words.length > 0 ? <WordList words={words} /> : <EmptyList filters={filters} />}
          <Pagination filters={filters} total={total} />
        </section>
      </div>
    </>
  );
}

function EmptyList({ filters }: { filters: Filters }) {
  const isFiltered = filters.search || filters.level || filters.category || filters.frequency || filters.page > 1;
  const message = isFiltered
    ? "Aucun mot ne correspond à ces filtres."
    : filters.list === "perso"
      ? "Tu n'as pas encore ajouté de mot. Note ici ceux que tu croises."
      : filters.list === "acquis"
        ? "Aucun mot acquis pour l'instant. Un mot le devient après la révision du 21e jour."
        : "Ta liste est vide. Ouvre une fiche et appuie sur « Apprendre ce mot ».";
  const action = isFiltered
    ? { href: catalogHref({ list: filters.list }), label: "Effacer les filtres" }
    : filters.list === "perso"
      ? { href: "/vocabulary/new", label: "Ajouter un mot" }
      : { href: "/vocabulary", label: "Voir tous les mots" };
  return (
    <div className="rounded-2xl border border-dashed border-line-strong p-6">
      <p>{message}</p>
      <Link href={action.href} className={buttonClass("secondary", "mt-4")}>
        {action.label}
      </Link>
    </div>
  );
}
