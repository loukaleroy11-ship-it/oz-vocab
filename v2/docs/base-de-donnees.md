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

La vue `vocabulary_catalog` donne une ligne par mot visible, avec l'état d'apprentissage.

## Test de niveau

Il pose 7 questions de vocabulaire, 7 de grammaire et 5 de lecture, parmi 65. Il commence en A2 et
change de difficulté d'un niveau à la fois. Le niveau retenu est le plus probable au vu des réponses,
de A1 à C1. Sur 120 personnes simulées, qui se trompent parfois, il tombe juste deux fois sur trois
et à un niveau près dans 99 % des cas. La difficulté des questions n'a pas encore été vérifiée avec de
vrais élèves. La correction se fait dans la base : le navigateur ne reçoit jamais la bonne réponse.

## Droits

| Données | Membre | Éditeur ou administrateur |
|---|---|---|
| Profil, préférences, objectifs | Lit et modifie les siens | Pareil |
| Autres données personnelles | Lit les siennes | Pareil |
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
