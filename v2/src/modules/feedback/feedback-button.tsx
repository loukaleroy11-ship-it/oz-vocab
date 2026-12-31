"use client";

import { MessageSquare } from "lucide-react";
import { usePathname } from "next/navigation";
import { useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { ChoiceGroup } from "@/components/ui/choice-group";
import { Notice } from "@/components/ui/notice";
import { TextArea } from "@/components/ui/text-area";
import { useFormAction } from "@/lib/use-form-action";
import { sendFeedback } from "./actions";
import { FEEDBACK_KINDS } from "./domain";

/** S'ouvre par-dessus la page, pour ne pas perdre l'exercice en cours. */
export function FeedbackButton({ className }: { className?: string }) {
  const dialog = useRef<HTMLDialogElement>(null);
  // Nouvelle clé après un envoi réussi : le formulaire suivant repart vide.
  const [draft, setDraft] = useState(0);
  const close = () => dialog.current?.close();

  return (
    <div className={className}>
      <Button variant="secondary" className="w-full sm:w-auto" onClick={() => dialog.current?.showModal()}>
        <MessageSquare aria-hidden className="size-5" />
        Donner mon avis
      </Button>
      <dialog
        ref={dialog}
        aria-label="Donner mon avis"
        className="m-auto max-h-[calc(100dvh-2rem)] w-[calc(100%-2rem)] max-w-lg overflow-y-auto rounded-2xl bg-surface p-5 text-ink backdrop:bg-black/50 sm:p-6"
      >
        <FeedbackForm
          key={draft}
          onClose={close}
          onDone={() => {
            close();
            setDraft((value) => value + 1);
          }}
        />
      </dialog>
    </div>
  );
}

function FeedbackForm({ onClose, onDone }: { onClose: () => void; onDone: () => void }) {
  const pathname = usePathname();
  const { state, pending, onSubmit } = useFormAction(sendFeedback);
  const errors = state.fieldErrors ?? {};

  if (state.status === "success") {
    return (
      <div className="space-y-5">
        <Notice tone="success">{state.message}</Notice>
        <Button onClick={onDone}>Fermer</Button>
      </div>
    );
  }
  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-5">
      <h2 className="text-xl font-semibold">Donner mon avis</h2>
      <input type="hidden" name="page" value={pathname} />
      <ChoiceGroup legend="C'est à propos de" name="kind" options={FEEDBACK_KINDS} error={errors.kind} />
      <TextArea label="Ton avis" name="message" rows={5} maxLength={2000} error={errors.message} />
      <p className="text-base text-muted">
        Ton prénom, la page ouverte et ton type d&apos;appareil sont envoyés avec ton avis.
      </p>
      {state.message && <Notice tone="error">{state.message}</Notice>}
      <div className="flex flex-wrap gap-3">
        <Button type="submit" pending={pending}>
          Envoyer
        </Button>
        <Button variant="secondary" type="button" onClick={onClose}>
          Annuler
        </Button>
      </div>
    </form>
  );
}
