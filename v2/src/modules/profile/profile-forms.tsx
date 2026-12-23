"use client";

import { Button } from "@/components/ui/button";
import { ChoiceGroup } from "@/components/ui/choice-group";
import { Field } from "@/components/ui/field";
import { Notice } from "@/components/ui/notice";
import type { FormState } from "@/lib/form-state";
import { useFormAction } from "@/lib/use-form-action";
import { updatePreferences, updateProfile } from "./actions";
import { ACCENTS, INTERESTS, LEARNING_REASONS, THEMES } from "./options";
import type { Account } from "./queries";
import { TimezoneField } from "./timezone-field";

function FormResult({ state }: { state: FormState }) {
  if (state.status === "idle") return null;
  return <Notice tone={state.status}>{state.message}</Notice>;
}

export function ProfileForm({ account }: { account: Account }) {
  const { state, pending, onSubmit } = useFormAction(updateProfile);
  const errors = state.fieldErrors ?? {};
  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-6">
      <Field
        label="Prénom ou pseudo"
        name="displayName"
        autoComplete="given-name"
        defaultValue={account.displayName}
        error={errors.displayName}
        className="max-w-md"
      />
      <ChoiceGroup
        legend="Ma raison d'apprendre"
        name="learningReason"
        options={LEARNING_REASONS}
        defaultValue={account.learningReason}
        error={errors.learningReason}
      />
      <ChoiceGroup
        legend="Mes centres d'intérêt"
        name="interests"
        options={INTERESTS}
        multiple
        defaultValue={account.interests}
        error={errors.interests}
      />
      <TimezoneField fallback={account.timezone} />
      <FormResult state={state} />
      <Button type="submit" pending={pending}>
        Enregistrer le profil
      </Button>
    </form>
  );
}

export function PreferencesForm({ account }: { account: Account }) {
  const { state, pending, onSubmit } = useFormAction(updatePreferences);
  const errors = state.fieldErrors ?? {};
  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-6">
      <ChoiceGroup
        legend="Thème"
        name="theme"
        options={THEMES}
        defaultValue={account.theme}
        error={errors.theme}
      />
      <ChoiceGroup
        legend="Accent préféré"
        hint="Il servira dès que la prononciation sera disponible, avec le vocabulaire."
        name="accent"
        options={ACCENTS}
        defaultValue={account.accent}
        error={errors.accent}
      />
      <FormResult state={state} />
      <Button type="submit" pending={pending}>
        Enregistrer les préférences
      </Button>
    </form>
  );
}
