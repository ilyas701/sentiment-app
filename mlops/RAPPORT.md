# TP 5 : MLflow et DVC, rapport

**Étudiant :** Ilyas Errifay, 5IADC, groupe G2, EMSI Centre
**Projet :** `sentiment-app`, dossier `mlops/`
**Outils :** Python 3.11.9, MLflow 3.18.0, DVC 3.67.1, scikit-learn 1.7.2 (Windows). Base de suivi : `MLFLOW_TRACKING_URI=sqlite:///mlflow.db`.

## 1. Données et pipeline

- `python src/make_demo.py` : 290 avis (68 positifs, 67 négatifs, 155 neutres), graine 42. Hash DVC du CSV : `205630c926e422cfb6187fde9e5e450d`.
- Le CSV est suivi par DVC (`data/demo_reviews.csv.dvc`) et envoyé sur un stockage distant local (`monstockage`, dossier `C:\dvc-remote`).
- `dvc.yaml` décrit deux étapes, `prepare` puis `train`. `dvc dag` affiche `prepare -> train`, car `train` dépend de `data/prepared`, la sortie de `prepare`.
- `prepare` : `train : 217 avis, test : 73 avis -> data/prepared`.
- `train` (configuration de référence, `ngram_max: 2`, `min_df: 2`) : `F1 macro (test) : 0.8998`.

**Relance sélective.** En passant `min_df` de 2 à 3, `dvc repro` ne relance que l'étape `train`, car `min_df` n'est déclaré que dans cette étape. `prepare` est sautée. Le F1 reste à 0.8998 : les termes vus exactement deux fois ne changent aucune prédiction du jeu de test. Une seconde exécution de `dvc repro` ne recalcule rien. Après l'essai, `params.yaml` a été remis à `min_df: 2`.

## 2. Les trois essais

| ngram_max | F1 macro (test) | Taille du vocabulaire | Run MLflow |
| --- | --- | --- | --- |
| 1 | **0.9155** | 102 | `f2bbaa9d3e5b48a29e0e0dd18a3bdb5d` |
| 2 (référence) | 0.8998 | 318 | `d9949248bfce4419a52356ef2fcd88aa` |
| 3 | 0.8674 | 663 | `0de561b9e4304d5ab3e3ce51f5b4d189` |

Les runs sont dans l'expérience `sentiment-app`, nommés `tfidf-logreg-ngram{n}`. Ils ont été comparés dans `mlflow ui --backend-store-uri "$MLFLOW_TRACKING_URI"`.

Mes scores ne sont pas ceux de l'énoncé (0.8445, 0.8368 et 0.7693), parce que mon jeu de 290 avis n'est pas le même. Le classement est le même : n = 1 donne le meilleur score, n = 3 le moins bon.

## 3. Promotion

- `python src/promote.py` avec `min_f1: 0.80` donne `Promu : version 1 (F1 0.9155, run f2bbaa9d3e5b48a29e0e0dd18a3bdb5d)`, avec le code de retour 0. Le modèle `sentiment` version 1 porte l'alias `champion`.
- MLflow 3 affiche l'avertissement « has no artifacts at artifact path 'model' ». Il est attendu : le modèle est un modèle journalisé (`models:/m-...`) et l'enregistrement réussit.
- **Refus sous le seuil.** Avec le seuil de l'énoncé (0.85), mon meilleur run (0.9155) passe encore. J'ai donc pris 0.92 : `Refusé : F1 0.9155 < seuil 0.92 (run f2bbaa9d3e5b48a29e0e0dd18a3bdb5d)`, code de retour 1, aucun alias déplacé. Le seuil a ensuite été remis à 0.80.
- Chaque promotion acceptée crée une nouvelle version, même si le meilleur run n'a pas changé. Relancer `promote.py` sans nouvel entraînement ajoute donc une version 2 identique à la version 1.

## 4. Prédiction

```text
$ python src/predict.py "Le film est excellent, je recommande." "Le service est décevant."
positif  Le film est excellent, je recommande.
neutre   Le service est décevant.

$ python src/predict.py --registre "Le film est excellent, je recommande." "Le service est décevant."
positif  Le film est excellent, je recommande.
negatif  Le service est décevant.
```

Les deux chemins ne servent pas le même modèle. `charger` lit `models/sentiment.joblib`, produit par le dernier `dvc repro` (n = 2). `charger_registre` charge `models:/sentiment@champion`, le run n = 1. Les deux donnent le même résultat seulement quand le champion est aussi le dernier modèle entraîné. C'est le test `test_registre_donne_le_meme_resultat_que_le_local` qui vérifie ce cas.

**Limite.** Pour « Le service est décevant. », le modèle n = 2 donne des probabilités de 0.369 (négatif), 0.369 (neutre) et 0.261 (positif). Le neutre est la classe la plus fréquente (116 avis sur 217). Chaque avis neutre contient aussi une critique, donc un mot comme « décevant » apparaît autant dans les avis neutres que dans les négatifs. Une phrase courte, avec une seule critique et rien d'autre, tombe donc à la frontière entre négatif et neutre.

## 5. Tests

Exercice de l'étape 9 : `construire_pipeline(0, 2, 42)` ne levait aucune erreur, car `TfidfVectorizer(ngram_range=(1, 0))` n'est vérifié qu'au moment de `fit`. `construire_pipeline` refuse maintenant `ngram_max < 1` avec une `ValueError`. Le test `test_ngram_max_inferieur_a_1_refuse` couvre les valeurs 0 et -1.

```text
$ pytest -q
...............................                                          [100%]
31 passed
```

| Fichier | Tests | Ce qu'il vérifie |
| --- | --- | --- |
| `tests/test_make_demo.py` | 4 | 290 avis, labels et effectifs, avis uniques, reproductibilité |
| `tests/test_prepare.py` | 5 | nettoyage, retrait des vides et des doublons, découpage stratifié sans recouvrement |
| `tests/test_train.py` | 7 | F1 dans [0, 1], paramètres du pipeline, effet de `ngram_max` sur le vocabulaire, reproductibilité, fichiers de sortie, refus de `ngram_max < 1` (2 cas) |
| `tests/test_mlflow_tracking.py` | 5 | run terminé, paramètres, métrique égale à `metrics.json`, artefact et modèle rechargeables, option `--ngram-max` |
| `tests/test_promote.py` | 3 | promotion acceptée avec alias sur le meilleur run, refus sous le seuil sans modèle enregistré, refus sans expérience |
| `tests/test_predict.py` | 3 | une étiquette par avis, orientation des probabilités, même résultat en local et par le registre |
| `tests/test_pipeline_files.py` | 4 | cohérence entre `dvc.yaml`, `params.yaml`, `MLproject` et `python_env.yaml` |

Chaque test écrit ses runs dans une base SQLite temporaire (fixture `suivi_isole` de `tests/conftest.py`). Les tests ne touchent donc jamais `mlflow.db` ni `models/`.

## 6. MLflow Projects (bonus)

`MLproject` déclare le point d'entrée `train` avec le paramètre `ngram_max` (défaut 2, comme `params.yaml`). `python_env.yaml` décrit l'environnement (Python 3.11, `requirements.txt`).

```text
$ dvc repro
$ mlflow run . -e train -P ngram_max=3 --experiment-name sentiment-app --env-manager local
F1 macro (test) : 0.8674 | run MLflow : <identifiant>
```

Le score est celui de l'essai n = 3 du tableau, ce qui confirme que `MLproject` passe bien le paramètre à `src/train.py`.

## 7. Réponses aux questions

**Question de réflexion : pourquoi un vocabulaire plus long ne gagne pas toujours ?**
Le jeu d'entraînement ne compte que 217 avis. Passer de n = 1 à n = 3 fait passer le vocabulaire de 102 à 663 colonnes. La plupart des nouveaux groupes de mots n'apparaissent que deux ou trois fois. Le modèle a donc beaucoup plus de poids à apprendre avec autant d'exemples, et il apprend des détails propres au jeu d'entraînement (sur-apprentissage). Dans ce jeu, le sens d'un avis tient presque entièrement dans un mot de jugement (« excellent », « décevant »). Les groupes de deux ou trois mots associent surtout ce jugement à un sujet tiré au hasard (« le colis est », « l'hôtel m'a »), donc ils ajoutent du bruit plutôt que de l'information. Enfin, la normalisation TF-IDF répartit le poids d'un avis sur plus de colonnes, ce qui dilue le poids des mots utiles. Un vocabulaire plus long aide quand le sens dépend de l'ordre des mots (« pas bon ») et que le jeu est assez grand pour voir chaque groupe souvent.

**Question bonus : quelle est la différence de rôle entre `dvc.yaml` et `MLproject` ?**
`dvc.yaml` décrit le pipeline complet. Il déclare les étapes, leurs dépendances (code, données), leurs paramètres et leurs sorties. Avec `dvc.lock`, qui fige les hashs, DVC sait quelles étapes relancer et retrouve les données versionnées. `MLproject` décrit comment lancer un point d'entrée : la commande, ses paramètres et son environnement Python. C'est un format d'emballage et d'exécution, relié au suivi MLflow.

`MLproject` ne peut pas remplacer `dvc.yaml` pour reproduire tout le pipeline, pour quatre raisons :
- il ne connaît ni les données d'entrée ni les sorties, donc il ne peut pas savoir si `data/prepared` est à jour ;
- il n'enchaîne pas les étapes : `mlflow run -e train` suppose que `prepare` a déjà tourné, d'où le `dvc repro` qui le précède ;
- il ne garde aucun hash, donc il relance toujours tout, même quand rien n'a changé ;
- il ne versionne pas les données, alors que `dvc push` et `dvc pull` les partagent.

Les deux outils sont complémentaires : DVC garantit les mêmes données et les mêmes étapes, et MLflow garantit le même environnement et garde la trace de chaque run.

## 8. Justification du seuil `min_f1 = 0.80`

- **Plancher.** Un modèle qui répond toujours « neutre » (la classe majoritaire) obtient un F1 macro de 0.23 sur le jeu de test. Le hasard sur trois classes donne environ 0.33. Avec 0.80, il faut que les trois classes soient bien reconnues, et pas seulement la classe majoritaire.
- **Marge.** Le jeu de test ne compte que 73 avis : une seule erreur de plus ou de moins déplace le F1 d'environ un à deux points. Un seuil collé au meilleur score (0.9155) refuserait des modèles au hasard d'un découpage. 0.80 laisse une marge d'environ 0.07 sous le moins bon de mes essais (0.8674).
- **Rôle.** Le seuil ne sert pas à choisir le meilleur modèle, puisque `promote.py` prend déjà le meilleur run. Il sert de garde-fou : il bloque une régression nette, par exemple des données corrompues ou un paramètre aberrant, avant que l'alias `champion` ne soit déplacé.
- **Limite.** Sur un vrai projet, le seuil devrait venir d'un besoin métier (le coût d'un avis négatif classé positif, par exemple). Il faudrait aussi le mesurer sur un jeu de test plus grand.
