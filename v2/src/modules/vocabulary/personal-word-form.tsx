"use client";

import Link from "next/link";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { Notice } from "@/components/ui/notice";
import { Select } from "@/components/ui/select";
import { TextArea } from "@/components/ui/text-area";
import { useFormAction } from "@/lib/use-form-action";
import { deletePersonalWord, savePersonalWord } from "./actions";
import { WORD_CLASSES } from "./domain";

export type PersonalWordValues = {
  id: string;
  lemma: string;
  wordClass: string;
  translation: string;
  definition: string;
  note: string;
  exampleEn: string;
  exampleFr: string;
};

export function PersonalWordForm({ word }: { word?: PersonalWordValues }) {
  const { state, pending, onSubmit } = useFormAction(savePersonalWord);
  const errors = state.fieldErrors ?? {};
  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-6">
      {word && <input type="hidden" name="id" value={word.id} />}
      {state.link && <input type="hidden" name="confirm" value="oui" />}
      <Field
        label="Mot ou expression en anglais"
        name="lemma"
        lang="en"
        autoCapitalize="none"
        autoComplete="off"
        defaultValue={word?.lemma}
        error={errors.lemma}
      />
      <Field
        label="Traduction en français"
        hint="Plusieurs traductions ? Sépare-les par un point-virgule."
        name="translation"
        autoComplete="off"
        defaultValue={word?.translation}
        error={errors.translation}
      />
      <Select
        label="Nature"
        name="wordClass"
        emptyLabel="Choisir"
        options={WORD_CLASSES}
        defaultValue={word?.wordClass ?? ""}
        error={errors.wordClass}
      />
      <fieldset className="space-y-6 border-t border-line pt-6">
        <legend className="float-left mb-4 w-full text-muted">Le reste est facultatif.</legend>
        <TextArea
          label="Exemple en anglais"
          name="exampleEn"
          lang="en"
          defaultValue={word?.exampleEn}
          error={errors.exampleEn}
          className="clear-both"
        />
        <TextArea
          label="Traduction de l'exemple"
          name="exampleFr"
          defaultValue={word?.exampleFr}
          error={errors.exampleFr}
        />
        <TextArea
          label="Définition en anglais"
          name="definition"
          lang="en"
          defaultValue={word?.definition}
          error={errors.definition}
        />
        <TextArea label="Note personnelle" name="note" defaultValue={word?.note} error={errors.note} />
      </fieldset>
      {state.status === "error" && (
        <Notice tone="error">
          {state.message}{" "}
          {state.link && (
            <Link href={state.link.href} className="font-semibold underline underline-offset-4">
              {state.link.label}
            </Link>
          )}
        </Notice>
      )}
      <Button type="submit" pending={pending} className="w-full sm:w-auto">
        {word ? "Enregistrer" : state.link ? "Ajouter quand même" : "Ajouter à ma liste"}
      </Button>
    </form>
  );
}

export function DeletePersonalWord({ id }: { id: string }) {
  const { state, pending, onSubmit } = useFormAction(deletePersonalWord);
  return (
    <details>
      <summary className="inline-flex min-h-12 items-center font-semibold text-danger">Supprimer ce mot</summary>
      <form method="post" onSubmit={onSubmit} className="mt-2 space-y-4">
        <input type="hidden" name="id" value={id} />
        <p className="max-w-prose">Le mot et son historique de révision seront effacés définitivement.</p>
        <Button type="submit" variant="danger" pending={pending}>
          Supprimer définitivement
        </Button>
        {state.status === "error" && <Notice tone="error">{state.message}</Notice>}
      </form>
    </details>
  );
}
