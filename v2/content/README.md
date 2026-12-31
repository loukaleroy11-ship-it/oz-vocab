# Contenu pédagogique

Les fiches et les questions sont écrites ici, puis transformées en `supabase/seed.sql` :

```bash
npm run content:build
```

Elle réunit aussi les migrations et le contenu dans `supabase/install.sql`, pour installer une base vide
en une fois.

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
- `say: 2, 1` choisit la prononciation britannique puis américaine dans les dictionnaires, pour un mot
  qui en a plusieurs selon le sens (`close`, `live`, `read`, `use`). Sans cette ligne, c'est la première.
- `us: color` indique l'orthographe américaine, `region: en-AU` un usage régional.

Les textes ont été rédigés avec l'aide d'une IA et n'ont pas encore été relus par un enseignant. La
fiche l'indique à l'utilisateur.

## Une question du test de niveau

Voir `placement/questions.txt`. La première réponse est toujours la bonne : l'ordre est mélangé à la
construction. La bonne réponse n'est jamais envoyée au navigateur.

## Une leçon de grammaire

Un fichier par partie du parcours, dans `grammar/`. L'ordre des leçons est celui du fichier.

```
# adresse | tense, structure, modal ou style | niveau | titre français | titre anglais
fr: l'essentiel en français
en: l'essentiel en anglais simple
aff: construction = exemple      aussi neg (négation) et int (question), facultatifs
use: emploi = exemple            facultatif
rule: règle = exemple            facultatif
time: mot ; mot                  repères de temps, facultatif
ex: phrase = traduction          au moins deux
err: faux = juste = explication  au moins deux
--
d: difficulté de 1 à 3
ask: consigne
q: phrase avec ___
a: réponse juste, puis les fausses
why: explication
```

Il faut au moins six exercices. À la place des `a:`, on peut mettre `ok: réponse ; autre réponse` pour
une réponse écrite, ou remplacer `q:` par `order: phrase` et `fr: traduction` pour des mots à remettre dans l'ordre. Dans
ce cas, `ok:` donne les autres ordres acceptés. Les formes contractées et complètes sont ajoutées
automatiquement. Les exercices sur les verbes irréguliers viennent de `irregular-verbs.tsv`.

## Les enregistrements

`npm run content:build` liste dans `recordings.json` chaque texte que l'application fait écouter. Après
un ajout, créer les fichiers audio manquants, puis les ajouter au dépôt :

```bash
python3.12 -m venv .venv-audio
.venv-audio/bin/pip install kokoro-onnx faster-whisper scipy "misaki[en]" "torch<2.9" \
  https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl
.venv-audio/bin/python scripts/record-audio.py kokoro-v1.0.onnx voices-v1.0.bin
```

Les deux derniers fichiers viennent de https://github.com/thewh1teagle/kokoro-onnx/releases. Il faut
aussi `ffmpeg`. Un mot seul suit la prononciation affichée sur sa fiche. Chaque
enregistrement est vérifié par reconnaissance vocale ; ceux marqués « À ÉCOUTER » demandent une oreille. Pour refaire un
enregistrement, supprimer son fichier et relancer. `npm test` échoue si un enregistrement manque.
