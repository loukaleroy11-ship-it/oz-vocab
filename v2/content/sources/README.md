# Sources linguistiques

Ces fichiers servent uniquement à `scripts/build-content.mjs`. L'application affiche la source et la
licence de chaque information sur la fiche du mot.

| Fichier | Contenu | Licence |
|---|---|---|
| `wordfreq-en-3.1.1.tsv` | 20 000 mots les plus fréquents, extraits de [wordfreq 3.1.1](https://github.com/rspeer/wordfreq) (Robyn Speer). Réunit Wikipédia, sous-titres (dont SUBTLEX), presse, livres et web. | CC BY-SA 4.0 |
| `ngsls_stats.csv` | [NGSL-Spoken](https://www.newgeneralservicelist.com/ngsl-spoken) : fréquence à l'oral. Browne, C., Culligan, B. (2013). | CC BY-SA 4.0 |
| `cefrj-vocabulary-profile-1.5.csv` | [CEFR-J Wordlist 1.5](https://github.com/openlanguageprofiles/olp-en-cefrj) : niveaux A1 à B2. Compilée par Yukio Tono, Tokyo University of Foreign Studies. | Usage gratuit, y compris commercial, avec citation |
| `octanove-vocabulary-profile-c1c2-1.0.csv` | [Octanove Vocabulary Profile](https://github.com/openlanguageprofiles/olp-en-cefrj) : niveaux C1 et C2. | CC BY-SA 4.0 |
| `britfone.main.3.0.1.csv` | [Britfone](https://github.com/JoseLlarena/Britfone) : prononciation britannique. | MIT |
| `cmudict-top20k.dict` | [CMUdict](https://github.com/cmusphinx/cmudict) : prononciation américaine, réduite aux mots de wordfreq. | BSD 2 clauses |

Limites à connaître :

- wordfreq compte des formes écrites, sans distinguer leur nature : `work` a la même fréquence comme
  nom et comme verbe, et `went` n'est pas compté avec `go`.
- Aucune source libre ne mesure les expressions et les phrasal verbs. Leur fréquence n'est donc pas
  affichée, et leur niveau est estimé par la rédaction.
- Il n'existe pas ici de transcription australienne. Le site propose l'accent australien à l'écoute.
