import type { Metadata } from "next";
import Link from "next/link";
import { Logo } from "@/components/ui/logo";
import { PageHeader } from "@/components/ui/page-header";

export const metadata: Metadata = { title: "Confidentialité" };

export default function PrivacyPage() {
  return (
    <div className="mx-auto max-w-2xl px-5 py-8">
      <Link href="/" className="rounded-lg">
        <Logo />
      </Link>
      <main className="mt-10 space-y-6">
        <PageHeader title="Confidentialité" />
        <section>
          <h2 className="text-xl font-semibold">Ce qui est enregistré</h2>
          <p className="mt-1">
            Ton adresse e-mail, les réponses de ton profil, tes objectifs, ta progression et les avis
            que tu envoies, avec la page ouverte et ton type d&apos;appareil. Ton mot
            de passe est chiffré : personne ne peut le lire.
          </p>
        </section>
        <section>
          <h2 className="text-xl font-semibold">Si tu essaies sans compte</h2>
          <p className="mt-1">
            Aucune adresse e-mail n&apos;est demandée. Le reste est enregistré de la même façon, et un
            cookie garde ton essai sur cet appareil. Sans visite pendant 30 jours, l&apos;essai et tout
            ce qu&apos;il contient sont effacés. Tu peux aussi l&apos;effacer toi-même dans ton profil.
          </p>
        </section>
        <section>
          <h2 className="text-xl font-semibold">Ta voix</h2>
          <p className="mt-1">
            Les exercices au micro t&apos;enregistrent pour que tu puisses te réécouter. Cet enregistrement
            reste sur ton appareil et disparaît dès que tu passes à la suite. Il n&apos;est envoyé à personne.
          </p>
        </section>
        <section>
          <h2 className="text-xl font-semibold">À quoi ça sert</h2>
          <p className="mt-1">
            À adapter ton apprentissage et à le retrouver sur tous tes appareils. Tes avis servent à
            améliorer l&apos;application. Oz Vocab
            n&apos;utilise ni publicité ni outil de suivi.
          </p>
        </section>
        <section>
          <h2 className="text-xl font-semibold">Qui peut les voir</h2>
          <p className="mt-1">
            Les autres utilisateurs n&apos;ont jamais accès à tes données. L&apos;équipe d&apos;Oz Vocab lit
            les avis, avec ton prénom. Tout est hébergé par
            Supabase, notre prestataire de base de données.
          </p>
        </section>
        <section>
          <h2 className="text-xl font-semibold">Tes droits</h2>
          <p className="mt-1">
            Depuis ton profil, tu peux télécharger toutes tes données ou supprimer ton compte. La
            suppression efface ta progression immédiatement.
          </p>
        </section>
      </main>
    </div>
  );
}
