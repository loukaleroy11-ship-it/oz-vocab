import Link from "next/link";
import { buttonClass } from "@/components/ui/button";
import { Logo } from "@/components/ui/logo";
import { getSessionUser } from "@/lib/session";
import { TextLink } from "@/modules/auth/auth-card";

const PRINCIPLES = [
  {
    title: "Les mots qui servent d'abord",
    text: "Le vocabulaire suit la fréquence réelle de l'anglais, des plus utiles aux plus rares.",
  },
  {
    title: "Revus juste avant l'oubli",
    text: "Chaque mot revient au bon moment, selon ta mémoire et pas selon un calendrier figé.",
  },
  {
    title: "Utilisés pour de vrai",
    text: "Tu lis, tu écoutes, tu écris et tu parles avec un professeur IA qui ne corrige pas chaque faute.",
  },
];

export default async function HomePage() {
  const user = await getSessionUser();
  return (
    <div className="mx-auto max-w-5xl px-5 py-6 sm:px-8">
      <header className="flex items-center justify-between gap-4">
        <Logo />
        {!user && <TextLink href="/login">Se connecter</TextLink>}
      </header>
      <main>
        <section className="py-20 sm:py-28">
          <h1 className="max-w-3xl text-5xl leading-[1.05] font-bold tracking-tight sm:text-7xl">
            Apprends l&apos;anglais que tu vas vraiment utiliser.
          </h1>
          <p className="mt-6 max-w-xl text-xl text-muted">
            Oz Vocab s&apos;adapte à ton niveau, à ta mémoire et au temps que tu as aujourd&apos;hui.
          </p>
          <Link href={user ? "/dashboard" : "/signup"} className={buttonClass("primary", "mt-8")}>
            {user ? "Ouvrir mon tableau de bord" : "Créer mon compte"}
          </Link>
        </section>
        <section className="grid gap-8 border-t border-line py-12 sm:grid-cols-3">
          {PRINCIPLES.map(({ title, text }) => (
            <div key={title}>
              <h2 className="text-xl font-semibold">{title}</h2>
              <p className="mt-2 text-muted">{text}</p>
            </div>
          ))}
        </section>
        <p className="rounded-2xl bg-primary-soft p-5">
          <strong>Oz Vocab est en construction.</strong> Tu peux déjà évaluer ton niveau à l&apos;écrit,
          découvrir les premières fiches et ajouter tes propres mots. Les révisions sont la prochaine étape.
        </p>
      </main>
      <footer className="py-10">
        <TextLink href="/privacy">Confidentialité</TextLink>
      </footer>
    </div>
  );
}
