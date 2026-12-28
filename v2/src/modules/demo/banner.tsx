/** Dit, sur chaque page de la version d'essai, à qui appartient la progression affichée. */
export function DemoBanner({ isDemo }: { isDemo: boolean }) {
  return (
    <p className="mb-8 rounded-xl bg-primary-soft px-4 py-3 text-base">
      {isDemo
        ? "Profil de démonstration : rien ne touche à ton vrai compte. "
        : "Tu utilises ton vrai compte : ta progression est la même que sur le site officiel. "}
      {/* Un lien ordinaire : la page doit se recharger entièrement. */}
      <a href="/essai?neuf=1" className="font-semibold text-primary underline underline-offset-4 hover:text-primary-hover">
        {isDemo ? "Recommencer à zéro" : "Ouvrir une démonstration"}
      </a>
    </p>
  );
}
