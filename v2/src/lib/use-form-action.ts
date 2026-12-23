"use client";

import { startTransition, useActionState, type FormEvent } from "react";
import { idleState, type FormState } from "./form-state";

/**
 * Relie un formulaire à une action serveur. L'envoi passe par onSubmit car
 * <form action> viderait les champs, même quand la validation échoue.
 */
export function useFormAction(action: (state: FormState, data: FormData) => Promise<FormState>) {
  const [state, dispatch, pending] = useActionState(action, idleState);
  const onSubmit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    startTransition(() => dispatch(data));
  };
  return { state, pending, onSubmit };
}
