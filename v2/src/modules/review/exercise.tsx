"use client";

import { Volume2 } from "lucide-react";
import { useState, type FormEvent, type ReactNode, type Ref } from "react";
import { Button, buttonClass } from "@/components/ui/button";
import type { Accent } from "@/modules/vocabulary/domain";
import { ListenButton, useListen } from "@/modules/vocabulary/listen";
import { checkTyped, choicesFor, findGap, safeDefinition, type Exercise, type ReviewItem } from "./domain";

/** « open » : production libre, que l'utilisateur évalue lui-même. */
export type Outcome = "right" | "almost" | "wrong" | "open";
export type Answer = { outcome: Outcome; text?: string };

type ExerciseProps = {
  item: ReviewItem;
  exercise: Exercise;
  accent: Accent;
  headingRef: Ref<HTMLHeadingElement>;
  onAnswer: (answer: Answer) => void;
};

export function ExerciseView({ item, exercise, accent, headingRef, onAnswer }: ExerciseProps) {
  const title = (text: string) => (
    <h1 ref={headingRef} tabIndex={-1} className="text-lg font-semibold text-muted outline-none">
      {text}
    </h1>
  );
  const word = (
    <p lang="en" className="font-display text-4xl font-bold wrap-break-word">
      {item.lemma}
    </p>
  );
  const translation = <p className="text-3xl font-semibold">{item.translation}</p>;

  switch (exercise) {
    case "choose_translation":
      return (
        <Layout title={title("Que veut dire ce mot ?")}>
          <div className="flex flex-wrap items-center gap-2">
            {word}
            <ListenButton text={item.lemma} accent={accent} />
          </div>
          <Choices item={item} field="translation" onAnswer={onAnswer} />
        </Layout>
      );
    case "listen":
      return (
        <Layout title={title("Écoute, puis choisis le sens.")}>
          <ListenPrompt text={item.lemma} accent={accent} />
          <Choices item={item} field="translation" onAnswer={onAnswer} />
        </Layout>
      );
    case "choose_word":
      return (
        <Layout title={title("Comment le dit-on en anglais ?")}>
          {translation}
          <Choices item={item} field="lemma" onAnswer={onAnswer} />
        </Layout>
      );
    case "definition":
      return (
        <Layout title={title("Quel mot correspond à cette définition ?")}>
          <p lang="en" className="text-2xl leading-snug font-semibold">
            {item.definition}
          </p>
          <Choices item={item} field="lemma" onAnswer={onAnswer} />
        </Layout>
      );
    case "type_word":
      return (
        <Layout title={title("Écris-le en anglais.")}>
          {translation}
          <TypedAnswer item={item} onAnswer={onAnswer} />
        </Layout>
      );
    case "gap": {
      const gap = findGap(item)!;
      return (
        <Layout title={title("Complète la phrase.")}>
          <div>
            <p lang="en" className="text-2xl leading-snug font-semibold">
              {gap.before}
              <span aria-hidden>_____</span>
              <span className="sr-only">(mot manquant)</span>
              {gap.after}
            </p>
            <p className="mt-2 text-muted">{gap.translation}</p>
          </div>
          <TypedAnswer item={item} onAnswer={onAnswer} />
        </Layout>
      );
    }
    case "own_sentence":
      return (
        <Layout title={title("Écris une phrase avec ce mot.")}>
          {word}
          <FreeAnswer label="Ta phrase en anglais" onAnswer={onAnswer} />
        </Layout>
      );
    case "explain":
      return (
        <Layout title={title("Explique ce mot en anglais, avec tes mots.")}>
          {word}
          <FreeAnswer label="Ton explication en anglais" onAnswer={onAnswer} />
        </Layout>
      );
  }
}

function Layout({ title, children }: { title: ReactNode; children: ReactNode }) {
  return (
    <div className="space-y-6">
      {title}
      {children}
    </div>
  );
}

function ListenPrompt({ text, accent }: { text: string; accent: Accent }) {
  const { listen, message } = useListen();
  const [isShown, setIsShown] = useState(false);
  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" onClick={() => listen(text, accent)} className={buttonClass("primary", "min-h-16 px-8 text-lg")}>
          <Volume2 aria-hidden className="size-6" />
          Écouter
        </button>
        {!isShown && (
          <Button type="button" variant="secondary" onClick={() => setIsShown(true)}>
            Lire le mot à la place
          </Button>
        )}
      </div>
      {isShown && (
        <p lang="en" className="font-display text-4xl font-bold wrap-break-word">
          {text}
        </p>
      )}
      <p role="status" className="text-base text-muted empty:hidden">
        {message}
      </p>
    </div>
  );
}

type AnswerProps = { onAnswer: (answer: Answer) => void };

const choiceClass =
  "min-h-14 rounded-xl border border-line-strong bg-surface px-4 py-3 text-left text-lg wrap-break-word transition-colors hover:bg-sunken";

function Choices({ item, field, onAnswer }: AnswerProps & { item: ReviewItem; field: "lemma" | "translation" }) {
  return (
    <div className="grid gap-2 sm:grid-cols-2">
      {choicesFor(item, field).map((choice) => (
        <button
          key={choice}
          type="button"
          lang={field === "lemma" ? "en" : undefined}
          onClick={() => onAnswer({ outcome: choice === item[field] ? "right" : "wrong" })}
          className={choiceClass}
        >
          {choice}
        </button>
      ))}
      <button type="button" onClick={() => onAnswer({ outcome: "wrong" })} className={`${choiceClass} text-muted sm:col-span-2`}>
        Je ne sais pas
      </button>
    </div>
  );
}

function TypedAnswer({ item, onAnswer }: AnswerProps & { item: ReviewItem }) {
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const text = String(new FormData(event.currentTarget).get("answer"));
    onAnswer({ outcome: checkTyped(item, text), text });
  };
  // Départage les mots qui ont la même traduction, comme « like » et « love ».
  const definition = safeDefinition(item);
  return (
    <form onSubmit={submit} className="space-y-4">
      {definition && (
        <p lang="en" className="text-muted">
          {definition}
        </p>
      )}
      <div>
        <label htmlFor="answer" className="mb-1.5 block font-semibold">
          Ta réponse
        </label>
        <input
          id="answer"
          name="answer"
          lang="en"
          required
          maxLength={80}
          autoComplete="off"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          aria-describedby="answer-hint"
          className="min-h-14 w-full rounded-xl border border-line-strong bg-surface px-4 text-xl"
        />
        <p id="answer-hint" className="mt-1.5 text-base text-muted">
          Première lettre : <span lang="en">{item.lemma[0]}</span>
        </p>
      </div>
      <div className="flex flex-wrap gap-3">
        <Button type="submit">Vérifier</Button>
        <Button type="button" variant="secondary" onClick={() => onAnswer({ outcome: "wrong" })}>
          Je ne sais pas
        </Button>
      </div>
    </form>
  );
}

/** Le site ne corrige pas les textes libres : il montre un modèle pour comparer. */
function FreeAnswer({ label, onAnswer }: AnswerProps & { label: string }) {
  const [text, setText] = useState("");
  return (
    <form
      onSubmit={(event) => {
        event.preventDefault();
        onAnswer({ outcome: "open", text });
      }}
      className="space-y-4"
    >
      <div>
        <label htmlFor="answer" className="mb-1.5 block font-semibold">
          {label}
        </label>
        <textarea
          id="answer"
          lang="en"
          required
          rows={3}
          maxLength={500}
          value={text}
          onChange={(event) => setText(event.target.value)}
          aria-describedby="answer-hint"
          className="w-full rounded-xl border border-line-strong bg-surface px-4 py-3"
        />
        <p id="answer-hint" className="mt-1.5 text-base text-muted">
          Ton texte n&apos;est ni corrigé ni enregistré : tu le compareras à la fiche.
        </p>
      </div>
      <div className="flex flex-wrap gap-3">
        <Button type="submit">Comparer</Button>
        <Button type="button" variant="secondary" onClick={() => onAnswer({ outcome: "wrong" })}>
          Je ne sais pas
        </Button>
      </div>
    </form>
  );
}
