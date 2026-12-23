# Rapport du TP 8

Binôme : Ilyas Errifay et Othman Raji

## T1 : sortie du pipeline au seuil 0,80

Commande :

```powershell
docker run --rm -v "${PWD}:/app" tp8-kfp python lancer.py
```

Sortie :

```
train : 217 avis, test : 73 avis
10:24:38.069 - INFO - Task 'preparer' finished with status SUCCESS
ngram_max = 1 : F1 macro = 0.8445
10:24:40.287 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 2 : F1 macro = 0.8368
10:24:42.405 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 3 : F1 macro = 0.7693
10:24:44.420 - INFO - Task 'entrainer' finished with status SUCCESS
Meilleur F1 : 0.8445
10:24:44.993 - INFO - Task 'choisir' finished with status SUCCESS
Modèle promu (F1 = 0.8445)
10:24:45.601 - INFO - Task 'promouvoir' finished with status SUCCESS
10:24:45.617 - INFO - Pipeline 'sentiment-app' finished with status SUCCESS
Durée : 9.7 s (seuil 0.8, cache inactif)
```

Les trois F1 sont ceux du TP 5. Le meilleur, 0,8445, dépasse le seuil de 0,80 : le modèle est promu.

## T2 : graphe dessiné à la main (photo ou schéma)

![Graphe du pipeline](images/graphe_tp8.png)

Dépendances lues dans `pipeline.yaml` (`dependentTasks`) :

| Étape | Attend la fin de |
| --- | --- |
| `preparer` | rien, c'est le départ |
| `for-loop-2` (les trois `entrainer`) | `preparer` |
| `choisir` | `for-loop-2` |
| `condition-3` (contient `promouvoir`) | `choisir` |

## T3 : sortie au seuil 0,85, et pourquoi ce silence est gênant

Commande :

```powershell
docker run --rm -v "${PWD}:/app" tp8-kfp python lancer.py 0.85
```

Sortie :

```
train : 217 avis, test : 73 avis
10:43:43.807 - INFO - Task 'preparer' finished with status SUCCESS
ngram_max = 2 : F1 macro = 0.8368
10:43:45.847 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 1 : F1 macro = 0.8445
10:43:47.823 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 3 : F1 macro = 0.7693
Meilleur F1 : 0.8445
10:43:50.457 - INFO - Task 'choisir' finished with status SUCCESS
10:43:50.485 - INFO - Skipping conditional task condition-3 (condition evaluated to False)
10:43:50.487 - INFO - Pipeline 'sentiment-app' finished with status SUCCESS
Durée : 8.8 s (seuil 0.85, cache inactif)
```

Avec le seuil 0,85, le pipeline se termine avec SUCCESS, mais aucun modèle n'est promu, car notre meilleur F1 est 0,8445. L'étape `promouvoir` a été ignorée. On voit seulement une ligne « Skipping conditional task » dans la sortie.

SUCCESS veut donc dire que le pipeline a fonctionné sans erreur, pas que le modèle a été accepté. En production, c'est gênant : si le pipeline tourne seul la nuit, on voit SUCCESS le matin et on pense que le nouveau modèle est en service. En réalité, c'est toujours l'ancien, et personne n'est prévenu. Au TP 5, le refus arrêtait la chaîne avec un code d'erreur, donc on le voyait tout de suite.

## T4 : durées

| Lancement | Durée | Étapes exécutées |
| --- | --- | --- |
| Premier | 9,9 s | Toutes : `preparer`, trois `entrainer`, `choisir`, `promouvoir` |
| Deuxième, rien n'a changé | 0,1 s | Aucune |
| Troisième, `ngram_max = 4` ajouté | 3,5 s | `entrainer` (`ngram_max = 4`), `choisir`, `promouvoir` |

Au troisième lancement, `preparer` et les trois premiers essais viennent du cache. `choisir` est relancé car sa liste de scores contient une valeur de plus, et `promouvoir` car il reçoit le nouveau fichier produit par `choisir`. Le quatrième essai donne un F1 de 0,7564 : le modèle retenu reste celui de `ngram_max = 1`.

## T5 : code de signaler_refus, sorties à 0,85 et à 0,80

Le composant ajouté à `pipeline.py` :

```python
@dsl.component(base_image=IMAGE)
def signaler_refus(f1: float, seuil: float):
    """Signale que le modèle n'atteint pas le seuil."""
    print(f"Refus : F1 = {f1:.4f}, sous le seuil {seuil}")
```

La branche contraire, dans `pipeline_sentiment` :

```python
    with dsl.If(choix.outputs["Output"] >= seuil):
        promouvoir(candidat=choix.outputs["meilleur"], f1=choix.outputs["Output"])
    with dsl.Else():
        signaler_refus(f1=choix.outputs["Output"], seuil=seuil)
```

Sortie au seuil 0,85 (`python lancer.py 0.85`) :

```
train : 217 avis, test : 73 avis
10:59:42.889 - INFO - Task 'preparer' finished with status SUCCESS
ngram_max = 1 : F1 macro = 0.8445
10:59:45.079 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 2 : F1 macro = 0.8368
10:59:47.093 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 3 : F1 macro = 0.7693
10:59:49.050 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 4 : F1 macro = 0.7564
Meilleur F1 : 0.8445
10:59:51.589 - INFO - Task 'choisir' finished with status SUCCESS
Refus : F1 = 0.8445, sous le seuil 0.85
10:59:52.143 - INFO - Task 'signaler-refus' finished with status SUCCESS
10:59:52.163 - INFO - Skipping conditional task condition-4 (condition evaluated to False)
10:59:52.165 - INFO - Pipeline 'sentiment-app' finished with status SUCCESS
Durée : 11.4 s (seuil 0.85, cache inactif)
```

Sortie au seuil 0,80 (`python lancer.py 0.80`), sans les deux lignes techniques `KFP Executor` du début :

```
train : 217 avis, test : 73 avis
10:59:57.164 - INFO - Task 'preparer' finished with status SUCCESS
ngram_max = 1 : F1 macro = 0.8445
10:59:59.253 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 2 : F1 macro = 0.8368
11:00:01.295 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 3 : F1 macro = 0.7693
11:00:03.438 - INFO - Task 'entrainer' finished with status SUCCESS
ngram_max = 4 : F1 macro = 0.7564
Meilleur F1 : 0.8445
11:00:06.201 - INFO - Task 'choisir' finished with status SUCCESS
11:00:06.217 - INFO - Skipping conditional task condition-5 (condition evaluated to False)
Modèle promu (F1 = 0.8445)
11:00:06.969 - INFO - Task 'promouvoir' finished with status SUCCESS
11:00:06.994 - INFO - Pipeline 'sentiment-app' finished with status SUCCESS
Durée : 12.0 s (seuil 0.8, cache inactif)
```

Le refus et la promotion ne s'affichent jamais ensemble, car `dsl.If` et `dsl.Else` sont deux branches contraires : une seule s'exécute. Le refus est maintenant visible dans la sortie, mais le pipeline finit toujours en SUCCESS.

## Réponses aux questions 1 à 5

À compléter.

## Interface Kubeflow (partie facultative, T6 à T10)

Le même pipeline a été exécuté sur un cluster Kubernetes local (Docker Desktop, kubeadm, v1.36.1) avec Kubeflow Pipelines 2.18.3. L'image `tp8-kfp:cluster` contient les bibliothèques et les données.

### Exécutions

| Exécution | Seuil | Durée | Résultat |
| --- | --- | --- | --- |
| Première | 0,80 | 4 min 27 s | `promouvoir` exécutée, `signaler_refus` ignorée |
| Deuxième | 0,85 | 1 min 40 s | `signaler_refus` exécutée, `promouvoir` ignorée ; les autres étapes viennent du cache |
| Troisième | 0,80 | 1 min 41 s | Relance au premier seuil, avec le cache |

![Durées des trois exécutions](images/kfp_durees.png)

Promotion au seuil 0,80 :

![Graphe de la promotion](images/kfp_promotion.png)

Refus au seuil 0,85 :

![Graphe du refus](images/kfp_refus.png)

Le journal de `signaler-refus` contient : `Refus : F1 = 0.8445, sous le seuil 0.85`.

Dans la liste des exécutions, la promotion et le refus ont la même coche verte. Il faut ouvrir le graphe pour les distinguer : c'est le silence déjà observé au T3.

### Réponses aux questions du T10

**1. Durée au T1 et au T8.** Le pipeline dure 9,7 s au T1 et 4 min 27 s sur le cluster. À nombre d'essais égal (quatre), c'est 12,0 s en local contre 267 s, soit environ 22 fois plus. Le calcul est le même. La différence vient surtout du démarrage des pods : chaque étape a le sien, avec en plus des pods qui la préparent. Le cache ramène la durée à 1 min 40 s, mais ne supprime pas ce coût.

**2. Essais en même temps.** Oui. Sur la capture ci-dessous, les quatre `entrainer` (`for-loop-2.0` à `for-loop-2.3`) sont en cours au même moment. C'est possible car aucun ne dépend d'un autre. En local, ils passaient l'un après l'autre.

![Les quatre essais en cours](images/kfp_essais_paralleles.png)

**3. Données dans l'image.** Un pod ne voit pas le dossier `tp8` de notre poste : sans les données dans l'image, `preparer` ne trouverait pas le fichier CSV. Pour 290 avis, c'est simple. Avec 10 Go, l'image serait très lourde et il faudrait la reconstruire à chaque changement des données. Nous mettrions plutôt les données dans un stockage partagé (par exemple compatible S3), versionnées avec DVC, et le pipeline recevrait seulement leur adresse dans le paramètre `source`.

**4. Kubeflow et MLflow.** L'interface Kubeflow montre l'enchaînement : le graphe, l'état et le journal de chaque étape, la branche ignorée, les étapes reprises du cache. MLflow ne montre pas cet enchaînement. Il sert à comparer les essais (paramètres et scores côte à côte) et à ranger les versions du modèle, avec l'alias `champion` du TP 5. Les deux outils se complètent.

### Difficultés rencontrées

| Message | Cause | Correction |
| --- | --- | --- |
| `Startup probe failed: HTTP probe failed with statuscode: 404` | `env/dev`, en version 2.18.3, installe les images `master`, qui ne répondent pas à `/apis/v1beta1/healthz` | Installer `env/platform-agnostic?ref=2.18.3` |
| `AutoMigrate failed: Error 1068 (42000): Multiple primary key defined` | La base avait déjà été préparée par la version `master` | Arrêter `ml-pipeline`, supprimer la base `mlpipeline`, puis relancer |
