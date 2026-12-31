import Link from "next/link";
import { buttonClass } from "@/components/ui/button";

export default function NotFound() {
  return (
    <main className="mx-auto flex min-h-dvh max-w-md flex-col items-start justify-center gap-4 px-5">
      <h1 className="text-3xl font-bold">Page introuvable</h1>
      <p className="text-muted">Le lien est peut-être incomplet, ou la page a changé d&apos;adresse.</p>
      <Link href="/" className={buttonClass()}>
        Revenir à l&apos;accueil
      </Link>
    </main>
  );
}
