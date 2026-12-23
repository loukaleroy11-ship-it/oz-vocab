"use client";

import { Button } from "@/components/ui/button";

export default function AppError({ retry }: { error: unknown; retry: () => void }) {
  return (
    <div className="max-w-prose space-y-4">
      <h1 className="text-2xl font-bold">Cette page n&apos;a pas pu se charger</h1>
      <p className="text-muted">
        Tes données sont en sécurité. Vérifie ta connexion, puis réessaie.
      </p>
      <Button onClick={() => retry()}>Réessayer</Button>
    </div>
  );
}
