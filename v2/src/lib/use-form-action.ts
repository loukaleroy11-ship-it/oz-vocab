"use client";

import { unstable_rethrow } from "next/navigation";
import { startTransition, useActionState, type FormEvent } from "react";
import { idleState, type FormState } from "./form-state";

/** Sans cette réponse, une coupure de connexion remplacerait la page et effacerait la saisie. */
const offlineState: FormState = {
  status: "error",
  message: "L'envoi a échoué. Vérifie ta connexion et réessaie : ta saisie est toujours là.",
};

/**
 * Relie un formulaire à une action serveur. L'envoi passe par onSubmit car
 * <form action> viderait les champs, même quand la validation échoue.
 */
export function useFormAction(action: (state: FormState, data: FormData) => Promise<FormState>) {
  const [state, dispatch, pending] = useActionState(async (previous: FormState, data: FormData) => {
    try {
      return await action(previous, data);
    } catch (error) {
      // Les redirections de Next.js passent aussi par ici : on les laisse suivre leur cours.
      unstable_rethrow(error);
      return offlineState;
    }
  }, idleState);
  const onSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    startTransition(() => dispatch(data));
  };
  return { state, pending, onSubmit };
}
