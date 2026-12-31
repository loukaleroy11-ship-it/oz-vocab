// Réunit les migrations et le contenu dans supabase/install.sql, un seul fichier
// pour installer une base vide depuis l'éditeur SQL de Supabase.
// Usage : npm run content:build
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const folder = fileURLToPath(new URL("../supabase/", import.meta.url));
const migrations = readdirSync(`${folder}migrations`).filter((name) => name.endsWith(".sql")).sort();
const history = migrations.map((name) => {
  const [, version, title] = /^(\d+)_(\w+)\.sql$/.exec(name);
  return `  ('${version}', '${title}')`;
});

const parts = [
  `-- Fichier généré par « npm run content:build ». Ne pas modifier à la main.
do $guard$
begin
  if to_regclass('public.profiles') is not null then
    raise exception 'Base déjà installée : rien à refaire.';
  end if;
end $guard$;`,
  ...migrations.map((name) => readFileSync(`${folder}migrations/${name}`, "utf8")),
  readFileSync(`${folder}seed.sql`, "utf8"),
  `-- Historique attendu par « supabase db push ».
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (version text primary key);
alter table supabase_migrations.schema_migrations
  add column if not exists statements text[], add column if not exists name text;
insert into supabase_migrations.schema_migrations (version, name) values
${history.join(",\n")};
`,
];
writeFileSync(`${folder}install.sql`, parts.join("\n"));
