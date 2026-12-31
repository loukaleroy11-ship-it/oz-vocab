"use client";

import "./globals.css";

/** Dernier recours : remplace toute la page, même le menu, si l'affichage échoue. */
export default function GlobalError() {
  return (
    <html lang="fr">
      <body className="min-h-dvh p-8 font-sans">
        <title>Page indisponible · Oz Vocab</title>
        <h1 className="text-2xl font-bold">Cette page n&apos;a pas pu se charger</h1>
        <p className="mt-3">Tes données sont en sécurité. Vérifie ta connexion, puis réessaie.</p>
        <button
          type="button"
          onClick={() => window.location.reload()}
          className="mt-6 min-h-12 rounded-xl bg-primary px-5 font-semibold text-on-primary"
        >
          Réessayer
        </button>
      </body>
    </html>
  );
}
