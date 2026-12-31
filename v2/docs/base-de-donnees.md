# Base de données

Le schéma complet est dans `supabase/migrations`. Les tables des phases 3 à 9 existent déjà, vides,
pour que leurs relations et leurs règles d'accès soient testées dès maintenant.

## Tables

| Domaine | Tables |
|---|---|
| Comptes | `auth.users` (gérée par Supabase), `profiles`, `user_preferences`, `user_roles` |
| Vocabulaire commun | `vocabulary_words`, `vocabulary_senses`, `vocabulary_examples`, `word_associations`, `vocabulary_pronunciations`, `vocabulary_frequencies`, `vocabulary_categories`, `vocabulary_word_categories`, `vocabulary_sources` |
| Vocabulaire personnel | `user_vocabulary`, et `vocabulary_words` avec un `owner_id` |
| Révision | `review_schedule`, `review_sessions`, `review_history` |
| Grammaire | `grammar_lessons`, `grammar_exercises`, `grammar_attempts`, `irregular_verbs` |
| Exercices | `exercises`, `exercise_attempts`, `listening_resources`, `reading_resources` |
| Évaluation | `placement_tests`, `placement_test_questions`, `placement_test_answers`, `skill_assessments` |
| Professeur IA | `ai_conversations`, `ai_messages`, `ai_feedback`, `recurring_mistakes`, `ai_learning_context`, `ai_usage` |
| Progression | `learning_goals`, `daily_activity`, `achievements`, vue `user_statistics` |
| Hors connexion | `offline_sync_queue`, `user_downloaded_content` |
| Qualité | `content_revisions` |

## Choix à connaître

- **`user_statistics` est une vue.** Les chiffres sont recalculés à partir des données enregistrées,
  donc ils ne peuvent pas être faux ou périmés.
- **Une fiche incomplète ne peut pas être publiée.** Un contrôle exige niveau, rang, fréquence
  sourcée, prononciation, sens, explications, exemple et associations. Seule exception : la fréquence
  des expressions et des phrasal verbs, qu'aucune source libre ne mesure.
- **Le contenu vient de `content/`.** `npm run content:build` produit `supabase/seed.sql`. Le relancer met
  à jour les fiches sans toucher à la progression. Tant qu'il n'y a pas d'interface
  d'administration, ces fichiers font référence : une correction faite dans la base serait écrasée.
- **Une fréquence a toujours une source** (`vocabulary_frequencies.source_id`).
- **Pas de doublon** pour un même mot et une même nature, tous niveaux confondus.
- **Chaque modification de contenu archive l'ancienne version** dans `content_revisions`.
- **Une réponse envoyée deux fois compte une fois**, grâce à `client_operation_id`.
- **Une ligne ne peut pas pointer vers la donnée d'un autre utilisateur** : les clés étrangères
  incluent `user_id`.

## Fonctions appelables par un utilisateur connecté

| Fonction | Rôle |
|---|---|
| `start_word`, `stop_word` | Suivre un mot, ou le retirer (mis de côté s'il a déjà été révisé) |
| `save_personal_word`, `delete_personal_word` | Gérer ses propres mots |
| `start_placement_test`, `current_placement_question`, `answer_placement_question` | Passer le test de niveau |
| `review_overview`, `start_review_session`, `current_review_session`, `submit_review` | Réviser |
| `grammar_series`, `answer_grammar_exercise` | Faire les exercices de grammaire |

La vue `vocabulary_catalog` donne une ligne par mot visible, avec l'état d'apprentissage.

## Test de niveau

Il pose 7 questions de vocabulaire, 7 de grammaire et 5 de lecture, parmi 65. Il commence en A2 et
change de difficulté d'un niveau à la fois. Le niveau retenu est le plus probable au vu des réponses,
de A1 à C1. Sur 120 personnes simulées, qui se trompent parfois, il tombe juste deux fois sur trois
et à un niveau près dans 99 % des cas. La difficulté des questions n'a pas encore été vérifiée avec de
vrais élèves. La correction se fait dans la base : le navigateur ne reçoit jamais la bonne réponse.

## Révision espacée

- **Parcours initial** : apprentissage le jour 1, puis révisions les jours 3, 7 et 21. « Difficile »
  répète l'étape deux fois plus tôt, « parfaitement » en saute une sans éviter celle du jour 21, un
  oubli ramène le mot le lendemain et recommence le parcours.
- **Ensuite**, l'algorithme public FSRS-6 prend le relais, avec ses paramètres par défaut. Il
  redemande un mot quand la probabilité de s'en souvenir descend à 90 %. Un test compare ses
  résultats à ceux de la bibliothèque de référence `py-fsrs`.
- **Acquis** : un mot l'est une fois le jour 21 réussi. Oublié, il redevient « en cours » jusqu'à ce
  que son intervalle atteigne de nouveau 14 jours.
- **Mot déjà acquis** : noté « je connais parfaitement », puis mis de côté par `stop_word`. L'application
  reconnaît ces mots à leur dernière note et les compte comme acquis (`getKnownWords`), sans changement de
  la base. Quand le catalogue dépassera quelques centaines de mots acquis, un vrai statut sera préférable.
- **Session** : 20 mots au plus. Les révisions dues passent d'abord, classées par retard, difficulté,
  fréquence, niveau et solidité du souvenir. S'il reste de la place, jusqu'à 10 nouveaux mots
  s'ajoutent : ceux que l'utilisateur a choisis, puis ceux de son niveau dans la limite de son
  objectif du jour. Une session interrompue se reprend pendant 24 heures.
- **Réglages** : table `private.review_settings`, modifiable sans toucher au code.
- **Doublons** : chaque réponse porte un identifiant créé par l'appareil, qui ne compte qu'une fois.

## Grammaire

- Une série compte 10 exercices au plus : ceux qui ne sont pas encore réussis d'abord, du plus facile
  au plus difficile.
- La base corrige. Le navigateur ne reçoit la solution qu'après la réponse. Les majuscules, la
  ponctuation et le choix entre forme contractée et forme complète ne comptent pas.
- La vue `grammar_progress` donne les résultats par leçon. Un exercice est réussi si sa dernière réponse
  est juste ; une leçon est acquise à 80 %.

## Droits

| Données | Membre | Éditeur ou administrateur |
|---|---|---|
| Profil, préférences, objectifs | Lit et modifie les siens | Pareil |
| Autres données personnelles | Lit les siennes | Pareil |
| Avis envoyés | Lit les siens, 20 envois par jour au plus | L'administrateur les lit tous, l'éditeur non |
| Essais sans compte | Mêmes droits qu'un compte sur ses propres données | Effacés après 30 jours sans visite, 200 ouvertures par jour au plus |
| Contenu publié | Lit | Lit et modifie |
| Brouillons, versions | Aucun accès | Lit et modifie (versions : lecture) |
| Réponses du test de positionnement | Aucun accès | Aucun accès par l'API |

Nommer un administrateur se fait uniquement dans l'éditeur SQL de Supabase :

```sql
insert into public.user_roles (user_id, role)
select id, 'admin' from auth.users where email = 'adresse@exemple.fr';
```

## Ajouter une table

Créer une migration avec `npx supabase migration new nom`. Rien n'est accessible par défaut : il faut
activer RLS, accorder les droits et écrire les règles. Une table personnelle doit aussi être ajoutée
à `src/modules/profile/personal-data.ts`, sinon les tests échouent.
