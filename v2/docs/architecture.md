# Architecture

## Technologies

| Besoin | Choix | Raison |
|---|---|---|
| Site et serveur | Next.js 16, React 19, TypeScript | Un seul projet pour les pages et l'API, déployable sur Vercel |
| Style | Tailwind CSS 4, composants maison | Palette centralisée dans `src/app/globals.css`, thèmes clair et sombre |
| Base et comptes | Supabase (PostgreSQL, Auth, RLS) | La base elle-même refuse l'accès aux données d'autrui |
| Validation | Zod | Même règle pour le formulaire et le serveur |
| Tests | Vitest, Playwright | Logique, règles SQL, parcours réels |

Aucun écart avec la stack demandée. Deux précisions :

- **Pas d'ORM.** Le client Supabase suffit et transmet l'identité de l'utilisateur à chaque requête,
  donc RLS s'applique partout. Un ORM se connecterait avec un compte qui contourne RLS.
- **Pas de clé secrète.** Aucune fonction actuelle n'a besoin de la clé `service_role`.

## Organisation

```
src/
  app/            Pages et routes. Assemblent les modules, sans logique métier.
  modules/        Un dossier par domaine : auth, profile, goals, dashboard, navigation, roadmap,
                  vocabulary, placement, review, games, play, challenge, limits, trial, grammar.
                  « demo » ne s'ouvre que sur les versions d'essai de Vercel, jamais sur le site.
  components/ui/  Composants réutilisables, sans connaissance du métier.
  lib/            Outils communs : session, Supabase, configuration, sécurité.
  proxy.ts        Premier filtre de chaque requête.
content/          Fiches de mots, leçons, questions du test et sources linguistiques.
scripts/          Construction de supabase/seed.sql à partir de content/.
supabase/
  migrations/     Schéma de la base, dans l'ordre.
  seed.sql        Contenu pédagogique, généré.
  templates/      E-mails de confirmation et de mot de passe oublié.
tests/            unit, database, e2e.
```

Dans un module : `queries.ts` lit, `actions.ts` écrit, `schema.ts` valide, `domain.ts` ou une
fonction dédiée calcule sans dépendre de la base. Un module futur (vocabulaire, révision…) ajoute
son dossier et retire sa ligne de `modules/roadmap/sections.ts`.

## Sécurité

Une requête passe par trois barrières indépendantes :

1. `src/proxy.ts` renouvelle la session et renvoie les visiteurs vers la connexion.
2. Chaque page et chaque action revérifient la session (`src/lib/session.ts`).
3. PostgreSQL applique RLS : même une erreur dans le code ne montre pas les données d'un autre.

Autres protections :

- **Tentatives de connexion.** Les formulaires appellent Supabase Auth depuis le navigateur. Ses
  limites portent ainsi sur l'adresse IP du visiteur, pas sur celle de notre serveur.
- **Liens par e-mail.** Ils s'ouvrent sur n'importe quel appareil, servent une fois, et demandent un
  appui : une messagerie qui prévisualise le lien ne l'use pas.
- **Scripts.** La politique de contenu n'exécute que les scripts signés par le serveur.
- **Redirections.** `safeNextPath` refuse toute adresse extérieure.
- **Progression.** Les tables de révision, d'activité et de niveau sont en lecture seule depuis le
  navigateur. Seules des fonctions serveur les rempliront.

## Prononciation

Tout ce que le catalogue et les leçons font écouter a un enregistrement britannique et un américain
dans `public/audio/`, créés par `scripts/record-audio.py` avec une voix de synthèse libre (Kokoro-82M,
Apache 2.0). Le site ne dépend donc pas des voix de l'appareil, absentes ou muettes chez beaucoup de
gens. Celles-ci restent utilisées pour l'accent australien, quand il existe, et pour les mots
personnels. Si l'accent demandé manque, la page dit lequel est lu à la place.

## Voix et textes libres

Aucune voix n'est analysée : l'enregistrement reste dans la mémoire de la page, sert à se réécouter à
côté du modèle, puis disparaît. La reconnaissance vocale des navigateurs est écartée, car elle envoie
la voix à leur éditeur. À l'écrit, une phrase identique au modèle est juste à coup sûr (majuscules,
ponctuation et formes contractées ne comptent pas) ; sinon le site montre les écarts et la personne
tranche. `playableStep` remplace un exercice oral par un exercice écrit pour qui ne peut pas écouter
ou parler, ou n'a pas de micro.

## Badges

`src/modules/badges` les calcule à chaque lecture à partir de cumuls qui ne baissent pas, sans rien
écrire dans la base. Les leçons d'exercices ne sont pas enregistrées : elles ne comptent donc pas.

## Règles pour l'IA (phase 6)

Une interface interne unique entre l'application et le fournisseur, pour pouvoir en changer. Chaque
appel reçoit un contexte court (niveau, objectif, mots utiles, erreurs récurrentes), rend une
réponse structurée validée par Zod, et inscrit sa consommation dans `ai_usage`, qui sert aux limites
par utilisateur. L'IA ne modifie jamais un niveau : seul un résultat enregistré le peut.
