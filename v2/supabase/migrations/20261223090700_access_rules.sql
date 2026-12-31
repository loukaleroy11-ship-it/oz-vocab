-- Droits d'accès du contenu commun et des données personnelles.
-- Un test (tests/database) vérifie que chaque table a RLS et isole les utilisateurs.

-- 1. Données personnelles : lecture par leur propriétaire uniquement.
--    Les écritures seront ouvertes module par module, avec leurs fonctions serveur.
do $$
declare t text;
begin
  foreach t in array array[
    'user_vocabulary', 'review_sessions', 'review_schedule', 'review_history',
    'grammar_attempts', 'exercise_attempts',
    'placement_tests', 'placement_test_answers', 'skill_assessments',
    'ai_conversations', 'ai_messages', 'ai_feedback', 'recurring_mistakes',
    'ai_learning_context', 'ai_usage',
    'learning_goals', 'daily_activity', 'achievements',
    'offline_sync_queue', 'user_downloaded_content'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire ses donnees" on public.%I for select to authenticated
         using (user_id = (select auth.uid()))', t);
  end loop;
end $$;

grant select on public.user_statistics to authenticated, service_role;

-- Objectifs : choisis librement par l'utilisateur.
grant insert (user_id, kind, target), update (user_id, kind, target), delete on public.learning_goals to authenticated;
create policy "creer ses objectifs" on public.learning_goals for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "modifier ses objectifs" on public.learning_goals for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "supprimer ses objectifs" on public.learning_goals for delete to authenticated
  using (user_id = (select auth.uid()));

-- 2. Contenu avec statut : les membres lisent ce qui est publié, l'équipe gère tout.
do $$
declare t text;
begin
  foreach t in array array[
    'grammar_lessons', 'grammar_exercises', 'irregular_verbs',
    'listening_resources', 'reading_resources', 'exercises', 'placement_test_questions'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire le contenu publie" on public.%I for select to authenticated
         using (status = ''published'' or (select private.can_edit_content()))', t);
    execute format(
      'create policy "gerer le contenu" on public.%I for all to authenticated
         using ((select private.can_edit_content()))
         with check ((select private.can_edit_content()))', t);
    if t <> 'placement_test_questions' then
      execute format('grant select on public.%I to authenticated', t);
    end if;
  end loop;
end $$;

-- Les réponses attendues du test ne sont pas lisibles depuis l'API.
grant select (id, skill, cefr_level, type, prompt, status, created_at)
  on public.placement_test_questions to authenticated;

-- 3. Référentiels sans statut.
do $$
declare t text;
begin
  foreach t in array array['vocabulary_sources', 'vocabulary_categories'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('create policy "lire" on public.%I for select to authenticated using (true)', t);
    execute format(
      'create policy "gerer" on public.%I for all to authenticated
         using ((select private.can_edit_content()))
         with check ((select private.can_edit_content()))', t);
  end loop;
end $$;

-- 4. Mots : publiés, ou personnels pour leur propriétaire.
--    L'équipe gère le catalogue mais ne voit pas les mots personnels.
alter table public.vocabulary_words enable row level security;
grant select, insert, update, delete on public.vocabulary_words to authenticated;
grant all on public.vocabulary_words to service_role;
create policy "lire les mots" on public.vocabulary_words for select to authenticated using (
  owner_id = (select auth.uid())
  or (owner_id is null and (status = 'published' or (select private.can_edit_content())))
);
create policy "gerer le catalogue" on public.vocabulary_words for all to authenticated
  using (owner_id is null and (select private.can_edit_content()))
  with check (owner_id is null and (select private.can_edit_content()));

-- Les éléments d'une fiche suivent la visibilité de leur mot, filtrée par RLS.
do $$
declare t text;
begin
  foreach t in array array[
    'vocabulary_word_categories', 'vocabulary_pronunciations',
    'vocabulary_frequencies', 'vocabulary_senses'
  ] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire avec le mot" on public.%I for select to authenticated
         using (exists (select 1 from public.vocabulary_words w where w.id = word_id))', t);
    execute format(
      'create policy "gerer le catalogue" on public.%1$I for all to authenticated
         using ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_words w where w.id = word_id and w.owner_id is null))
         with check ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_words w where w.id = word_id and w.owner_id is null))', t);
  end loop;
  foreach t in array array['vocabulary_examples', 'word_associations'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format(
      'create policy "lire avec le sens" on public.%I for select to authenticated
         using (exists (select 1 from public.vocabulary_senses s where s.id = sense_id))', t);
    execute format(
      'create policy "gerer le catalogue" on public.%I for all to authenticated
         using ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_senses s join public.vocabulary_words w on w.id = s.word_id
           where s.id = sense_id and w.owner_id is null))
         with check ((select private.can_edit_content()) and exists (
           select 1 from public.vocabulary_senses s join public.vocabulary_words w on w.id = s.word_id
           where s.id = sense_id and w.owner_id is null))', t);
  end loop;
end $$;

-- 5. Historique des versions : équipe uniquement, en lecture seule.
alter table public.content_revisions enable row level security;
grant select on public.content_revisions to authenticated;
grant all on public.content_revisions to service_role;
create policy "consulter les versions" on public.content_revisions for select to authenticated
  using ((select private.can_edit_content()));
