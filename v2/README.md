# Oz Vocab 2.0

Plateforme d'apprentissage de l'anglais pour francophones : vocabulaire par fréquence, révision
espacée, grammaire et professeur IA, avec une progression enregistrée par compte.

**État : phases 1 et 2 terminées.** Comptes, profil, objectifs, tableau de bord et navigation
fonctionnent. Les sections Vocabulaire, Réviser, Prof IA, Grammaire, Pratique et Progrès annoncent
leur contenu mais ne sont pas encore construites.

| Document | Contenu |
|---|---|
| [docs/architecture.md](docs/architecture.md) | Choix techniques, organisation du code, sécurité |
| [docs/base-de-donnees.md](docs/base-de-donnees.md) | Tables, relations, règles d'accès |
| [docs/installation.md](docs/installation.md) | Lancer le projet, le mettre en ligne |
| [docs/plan.md](docs/plan.md) | Phases, services, coûts, risques |

Ce dossier `v2` est indépendant du reste du dépôt, qui contient le site actuel publié sur GitHub
Pages. Toutes les commandes se lancent depuis `v2`.

## Commandes

| Commande | Effet |
|---|---|
| `npm run dev` | Lance le site sur http://localhost:3000 |
| `npm run lint` et `npm run typecheck` | Vérifient le code |
| `npm test` | Tests unitaires |
| `npm run test:db` | Tests de sécurité de la base (Supabase local requis) |
| `npm run test:e2e` | Parcours complets dans un navigateur (après `npm run build`) |
