"use client";

import { Button } from "@/components/ui/button";
import { ChoiceGroup } from "@/components/ui/choice-group";
import { Field } from "@/components/ui/field";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { completeOnboarding } from "./actions";
import { ACCENTS, DAILY_MINUTES, INTERESTS, LEARNING_REASONS } from "./options";
import type { Account } from "./queries";
import { TimezoneField } from "./timezone-field";

export function OnboardingForm({ account }: { account: Account }) {
  const { state, pending, onSubmit } = useFormAction(completeOnboarding);
  const errors = state.fieldErrors ?? {};

  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-8">
      <Field
        label="Comment veux-tu qu'on t'appelle ?"
        name="displayName"
        autoComplete="given-name"
        defaultValue={account.displayName}
        error={errors.displayName}
      />
      <ChoiceGroup
        legend="Pourquoi apprends-tu l'anglais ?"
        name="learningReason"
        options={LEARNING_REASONS}
        defaultValue={account.learningReason}
        error={errors.learningReason}
      />
      <ChoiceGroup
        legend="Combien de temps par jour ?"
        hint="On te proposera des objectifs qui tiennent dans ce temps."
        name="dailyMinutes"
        options={DAILY_MINUTES}
        defaultValue={String(account.dailyMinutes)}
        error={errors.dailyMinutes}
      />
      <ChoiceGroup
        legend="Quel accent veux-tu entendre en priorité ?"
        name="accent"
        options={ACCENTS}
        defaultValue={account.accent}
        error={errors.accent}
      />
      <ChoiceGroup
        legend="Qu'est-ce qui t'intéresse ?"
        hint="Facultatif. Tes textes et conversations s'en inspireront."
        name="interests"
        options={INTERESTS}
        multiple
        defaultValue={account.interests}
        error={errors.interests}
      />
      <TimezoneField fallback={account.timezone} />
      {state.status === "error" && <Notice tone="error">{errors.timezone ?? state.message}</Notice>}
      <Button type="submit" pending={pending} className="w-full sm:w-auto">
        Commencer
      </Button>
    </form>
  );
}
