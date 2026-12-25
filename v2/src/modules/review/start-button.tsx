"use client";

import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { startReview } from "./actions";

export function StartReviewButton({ label }: { label: string }) {
  const { state, pending, onSubmit } = useFormAction(startReview);
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <Button type="submit" pending={pending} className="min-h-14 px-8 text-lg">
        {label}
      </Button>
      {state.status === "error" && <Notice tone="error">{state.message}</Notice>}
    </form>
  );
}
