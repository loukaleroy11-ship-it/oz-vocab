"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { ChoiceGroup } from "@/components/ui/choice-group";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { DAILY_MINUTES } from "@/modules/profile/options";
import { updateGoals } from "./actions";
import { GOALS, type GoalTargets } from "./options";
import { suggestGoals } from "./suggest";

type GoalsFormProps = { targets: GoalTargets; dailyMinutes: number; wordsDue: number };

export function GoalsForm({ targets, dailyMinutes, wordsDue }: GoalsFormProps) {
  const { state, pending, onSubmit } = useFormAction(updateGoals);
  const [minutes, setMinutes] = useState(dailyMinutes);
  const [shown, setShown] = useState({ targets, revision: 0 });

  function suggest() {
    setShown({ targets: suggestGoals(minutes, wordsDue), revision: shown.revision + 1 });
  }

  return (
    <form method="post" noValidate onSubmit={onSubmit} className="space-y-6">
      <div onChange={(event) => setMinutes(Number((event.target as HTMLInputElement).value))}>
        <ChoiceGroup
          legend="Temps disponible par jour"
          name="dailyMinutes"
          options={DAILY_MINUTES}
          defaultValue={String(dailyMinutes)}
          error={state.fieldErrors?.dailyMinutes}
        />
      </div>
      <Button type="button" variant="secondary" onClick={suggest}>
        Proposer des objectifs adaptés
      </Button>
      {/* La clé change à chaque proposition pour réappliquer les choix par défaut. */}
      <div key={shown.revision} className="grid gap-6 lg:grid-cols-2">
        {GOALS.map((goal) => (
          <ChoiceGroup
            key={goal.kind}
            legend={goal.label}
            name={goal.kind}
            options={goal.choices.map((choice) => ({
              value: String(choice),
              label: choice === 0 ? "Aucun" : `${choice} ${goal.unit}`,
            }))}
            defaultValue={String(shown.targets[goal.kind] ?? 0)}
            error={state.fieldErrors?.[goal.kind]}
          />
        ))}
      </div>
      {state.status !== "idle" && <Notice tone={state.status}>{state.message}</Notice>}
      <Button type="submit" pending={pending}>
        Enregistrer les objectifs
      </Button>
    </form>
  );
}
