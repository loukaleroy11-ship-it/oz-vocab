# Installation et mise en ligne

## Sur un ordinateur

Il faut Node.js 22 et Docker.

```bash
npm install
npx supabase start        # affiche l'adresse et la clé « publishable »
cp .env.example .env.local # y coller ces deux valeurs
npm run dev
```

Les e-mails de test arrivent sur http://127.0.0.1:54324, jamais chez de vraies personnes.

## Variables d'environnement

| Variable | Où la trouver | Secrète |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | Supabase, Project Settings, API | Non |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | Supabase, Project Settings, API Keys | Non, la sécurité vient de RLS |
| `SITE_PUBLIC` | À laisser vide pendant l'essai, `true` pour ouvrir le site | Non |

## Mise en ligne

1. **Supabase.** Créer un projet. Région retenue : Singapour (`ap-southeast-1`). `vercel.json` place le
   serveur du site dans la même ville (`sin1`) ; changer les deux ensemble.
2. **Base.** `npx supabase link`, puis `npx supabase db push --include-seed`, qui charge aussi les fiches
   et les questions. À relancer après chaque modification du contenu.
3. **E-mails.** Dans Authentication > SMTP, renseigner un service d'envoi. L'envoi intégré à Supabase
   ne livre qu'aux membres de l'équipe et se limite à 2 e-mails par heure. Pour un essai, une adresse
   Gmail suffit (`smtp.gmail.com`, port 465, mot de passe d'application), avec 500 e-mails par jour au plus.
4. **Modèles d'e-mail.** Dans Authentication > Email Templates, coller `supabase/templates/confirmation.html`
   dans « Confirm sign up », `recovery.html` dans « Reset password » et `email_change.html` dans
   « Change email address ». Sans eux, les liens ne marchent que dans le navigateur qui les a demandés. Ne pas lancer
   `supabase config push` sans relire `config.toml` : il contient les adresses de développement.
5. **Mot de passe.** Dans Authentication, fixer la longueur minimale à 10.
6. **Vercel.** Importer le dépôt et ajouter les deux variables.
7. **Adresses.** Dans Authentication > URL Configuration, mettre l'adresse du site dans « Site URL »
   et `https://adresse-du-site/**` dans « Redirect URLs ».

## Essai privé, puis ouverture

Par défaut, le site demande aux moteurs de recherche de ne pas l'afficher. Cela ne bloque pas l'accès :
toute personne qui a l'adresse peut ouvrir les pages publiques. Pour empêcher les nouveaux comptes,
désactiver « Allow new users to sign up » dans Supabase, Authentication, une fois les comptes de test créés.

Pour ouvrir le site : réactiver les inscriptions, ajouter `SITE_PUBLIC=true` dans Vercel, puis redéployer.

## Essai sans compte

Le bouton « Essayer sans compte » n'apparaît que si Supabase l'autorise : dans Authentication >
Sign In / Providers, activer « Allow anonymous sign-ins » et garder « Allow new users to sign up ».
Avec les inscriptions fermées, Supabase refuse aussi les essais. Le bouton suit ce réglage en une
minute environ. Limites : 30 essais par heure et par adresse IP (Supabase), 200 par jour en tout
(base). Un essai sans visite pendant 30 jours est effacé, avec sa progression et ses avis.

## Sauvegardes

L'offre gratuite de Supabase n'en fait pas. Avant d'accueillir de vrais utilisateurs, passer à
l'offre Pro (sauvegarde quotidienne gardée 7 jours) ou programmer `npx supabase db dump`.
