"use client";

import { Search } from "lucide-react";
import Form from "next/form";
import { useId } from "react";
import { buttonClass } from "@/components/ui/button";
import { Select } from "@/components/ui/select";
import { CEFR_LEVELS } from "@/modules/dashboard/domain";
import { CATEGORIES, FREQUENCY_BANDS, type CatalogFilters as Filters } from "./domain";

/** Les filtres sont dans l'adresse : on peut revenir en arrière ou partager la page. */
export function CatalogFilters({ filters }: { filters: Filters }) {
  const id = useId();
  return (
    <Form
      action="/vocabulary"
      role="search"
      onChange={(event) => {
        if (event.target instanceof HTMLSelectElement) event.currentTarget.requestSubmit();
      }}
      className="grid grid-cols-3 gap-x-2 gap-y-4 sm:gap-x-4"
    >
      {filters.list !== "tous" && <input type="hidden" name="liste" value={filters.list} />}
      <div className="col-span-3">
        <label htmlFor={id} className="mb-1.5 block font-semibold">
          Chercher un mot
        </label>
        <div className="flex gap-2">
          <input
            id={id}
            type="search"
            name="q"
            defaultValue={filters.search}
            maxLength={80}
            placeholder="En anglais ou en français"
            autoCapitalize="none"
            className="min-h-12 w-full min-w-0 rounded-xl border border-line-strong bg-surface px-4 placeholder:text-muted"
          />
          <button type="submit" aria-label="Chercher" className={buttonClass("primary", "shrink-0")}>
            <Search aria-hidden className="size-5" />
          </button>
        </div>
      </div>
      <Select
        className="min-w-0"
        label="Niveau"
        name="niveau"
        emptyLabel="Tous"
        defaultValue={filters.level ?? ""}
        options={CEFR_LEVELS.map((level) => ({ value: level, label: level }))}
      />
      <Select
        className="min-w-0"
        label="Catégorie"
        name="categorie"
        emptyLabel="Toutes"
        defaultValue={filters.category ?? ""}
        options={CATEGORIES}
      />
      <Select
        className="min-w-0"
        label="Fréquence"
        name="frequence"
        emptyLabel="Toutes"
        defaultValue={filters.frequency ?? ""}
        options={FREQUENCY_BANDS}
      />
    </Form>
  );
}
