"use client";

import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { startPlacement } from "./actions";

export function StartButton({ label, variant }: { label: string; variant?: "primary" | "secondary" }) {
  const { state, pending, onSubmit } = useFormAction(startPlacement);
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-4">
      <Button type="submit" pending={pending} variant={variant}>
        {label}
      </Button>
      {state.status === "error" && <Notice tone="error">{state.message}</Notice>}
    </form>
  );
}
