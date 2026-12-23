# Contenu pédagogique

Les fiches et les questions sont écrites ici, puis transformées en `supabase/seed.sql` :

```bash
npm run content:build
```

La commande refuse une fiche incomplète, un doublon ou un mot sans niveau ni fréquence dans les
sources. Elle ne complète jamais une donnée manquante par une valeur inventée.

## Une fiche de mot

```
# mot | nature | options
register: informal            facultatif
fr: traduction ; autre traduction
def: définition simple en anglais
exp: explication en français
use: comment l'utiliser
gram: règles associées        facultatif
err: erreurs à éviter         facultatif
ex: phrase en anglais = traduction
col: association = traduction
syn: synonyme = traduction    facultatif
ant: contraire = traduction   facultatif
--
fr: deuxième sens, avec les mêmes lignes
```

- Nature : `verb`, `noun`, `adjective`, `adverb`, `preposition`, `pronoun`, `determiner`,
  `conjunction`, `interjection`, `number`, `other`.
- Options : `irregular` (verbe irrégulier), `connector` (connecteur logique), `phrasal`,
  `expression`, ou un niveau (`B1`). Le niveau est obligatoire pour les expressions et les phrasal
  verbs, absents des sources, et interdit pour les autres mots, dont le niveau vient de CEFR-J.
- `us: color` indique l'orthographe américaine, `region: en-AU` un usage régional.

Les textes ont été rédigés avec l'aide d'une IA et n'ont pas encore été relus par un enseignant. La
fiche l'indique à l'utilisateur.

## Une question du test de niveau

Voir `placement/questions.txt`. La première réponse est toujours la bonne : l'ordre est mélangé à la
construction. La bonne réponse n'est jamais envoyée au navigateur.
