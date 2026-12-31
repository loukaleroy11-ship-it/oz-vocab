"use client";

import { Check, Plus } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/ui/notice";
import { useFormAction } from "@/lib/use-form-action";
import { toggleWord } from "./actions";

export function FollowButton({ id, isFollowed, isKnown }: { id: string; isFollowed: boolean; isKnown: boolean }) {
  const { state, pending, onSubmit } = useFormAction(toggleWord);
  return (
    <form method="post" onSubmit={onSubmit} className="space-y-3">
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="follow" value={isFollowed ? "non" : "oui"} />
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        {isFollowed && (
          <span className="inline-flex items-center gap-2 font-semibold">
            <Check aria-hidden className="size-5 text-primary" />
            Dans ta liste
          </span>
        )}
        {isKnown && (
          <span className="inline-flex items-center gap-2 font-semibold">
            <Check aria-hidden className="size-5 text-primary" />
            Mot acquis, il ne revient plus
          </span>
        )}
        <Button type="submit" pending={pending} variant={isFollowed || isKnown ? "secondary" : "primary"}>
          {!isFollowed && !isKnown && <Plus aria-hidden className="size-5" />}
          {isFollowed ? "Retirer de ma liste" : isKnown ? "Le réviser à nouveau" : "Apprendre ce mot"}
        </Button>
      </div>
      {state.status === "error" && <Notice tone="error">{state.message}</Notice>}
    </form>
  );
}
