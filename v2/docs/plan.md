# Plan

## Phases

| Phase | Contenu | État |
| --- | --- | --- |
| 1 | Architecture et schéma de la base | Faite |
| 2 | Comptes, profil, tableau de bord, navigation, design | Faite |
| 3 | Vocabulaire : fiches, fréquence, niveaux, écoute, mots personnels | Faite, avec 204 fiches |
| 3 bis | Test de niveau adaptatif : vocabulaire, grammaire, lecture | Fait |
| 3 ter | Essai sans compte, transformable en compte sans perdre la progression | Fait |
| 4 | Révision espacée : sessions de 20 mots, algorithme adaptatif, bilan | Faite |
| 5 | Grammaire et conjugaison : 29 leçons, 346 exercices, 80 verbes irréguliers | Faite |
| 5 bis | Leçons d'exercices : deviner, paires, mot à trou, écoute, voix, traduction écrite | Fait |
| 5 ter | Badges calculés sur les résultats enregistrés | Fait |
| 6 | Professeur IA, à l'écrit et à la voix, propositions pour les mots personnels | À faire |
| 7 | Compréhension et expression longues, parties orale et rédaction du test de niveau | À faire |
| 8 | Progression, évaluations, bilans mensuels | À faire |
| 9 | Installation sur téléphone et mode hors connexion | À faire |
| 10 | Tests de sécurité et de charge, mise en production | À faire |

Le test de niveau suit la création du compte. Sa partie orale demande des enregistrements et l'IA :
elle viendra avec les phases 6 et 7. Le catalogue vise 8 000 mots de A1 à C1 ; il grandit lot par lot,
sans jamais publier de fiche incomplète. Les pages des sections à venir annoncent qu'elles ne sont pas
encore disponibles.

## Services et coûts

Tarifs relevés en décembre 2026, en dollars américains et par mois.

| Service | Usage | Gratuit | Payant |
| --- | --- | --- | --- |
| Supabase | Comptes et base de données | 500 Mo, mise en pause après une semaine sans activité, pas de sauvegarde | 25 $ |
| Vercel | Hébergement | Offre Hobby, réservée à un usage non commercial | 20 $ par développeur |
| Resend, ou un autre service SMTP | E-mails d'inscription et de mot de passe | 3 000 par mois, 100 par jour | 20 $ |
| Fournisseur d'IA | À partir de la phase 6 | Non | Selon l'usage, avec un plafond par utilisateur |

L'envoi d'e-mails intégré à Supabase ne sert que les membres de l'équipe du projet, à raison de deux
par heure. Il faut donc un service SMTP avant d'ouvrir les inscriptions.

## Risques

| Risque | Réponse |
| --- | --- |
| Qualité des fiches et des leçons | Une fiche incomplète ne peut pas être publiée. Les textes, rédigés avec l'aide d'une IA, restent à relire par un enseignant ; le site le dit |
| Licences des listes de mots | Vérifiées, voir `content/sources/README.md`. Les sources CC BY-SA imposent de citer l'origine, ce que fait chaque fiche, et de partager les données dérivées sous la même licence |
| Coût de l'IA | Limites par utilisateur et suivi des dépenses dès la première version |
| Niveau estimé trompeur | Un niveau n'est affiché que s'il repose sur des résultats, jamais comme une certification |
| Perte de données | Offre payante de Supabase avec sauvegardes avant d'accueillir du public |
