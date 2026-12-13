# Rapport de TP6 : conteneuriser l'API et la déployer avec Docker Compose

Binôme : Ilyas Errifay et Othman Raji (5IADC, G2)   Date : 13 décembre 2026

Poste de mesure : Windows 11, PowerShell 5.1, Docker Desktop (moteur 29.7.2, Linux), Docker Compose v5.5.1.
Toutes les mesures ont été prises avec `scripts/mesures_tp6.ps1`, qui enchaîne les contrôles T3 à T12. Son journal complet est dans `docs/mesures_tp6.txt`.

Adaptations au dépôt : le modèle s'appelle `models/sentiment.joblib` (et non `model.joblib`). L'API appelle `src/predict.py`, donc l'image copie aussi ce fichier. Les images installent `requirements-api.txt` et `requirements-ui.txt` (fournis par le kit) au lieu de `requirements.txt`, qui contient aussi torch, MLflow et DVC.

## 1. Mesures

Les tailles sont celles de la colonne `DISK USAGE` de `docker image ls`, c'est-à-dire l'image décompressée sur le disque. Entre parenthèses, la colonne `CONTENT SIZE` (couches compressées).

| Mesure | Valeur | Contrôle |
|---|---|---|
| Contexte envoyé à Docker, build v1 sans .dockerignore | **4,53 Go** (transfert : 940 s) | T3 |
| Contexte envoyé à Docker, build v1 avec .dockerignore | **141,88 ko** | T3 |
| Fichier .env visible dans l'image v1 construite sans .dockerignore (oui/non) | **oui** (avec `.venv`, `.git`, `models`, `mlops`, `data`) | T3 |
| Taille de l'image v1 sans .dockerignore | 7,07 Go (1,6 Go) | T3 |
| Taille de l'image v1 | **777 Mo** (222 Mo) | T4 |
| Temps de build v1 sans .dockerignore (s) | 1 259,9 | T3 |
| Temps de build v1 à froid (s) | **100,7** | T4 |
| Temps de build v1 relancé sans changement (s) | 1,1 | T4 |
| Temps de build v1 après modification de api/main.py (s) | **103,9** | T4 |
| Taille de l'image v2 | **602 Mo** (139 Mo) | T5 |
| Temps de build v2 à froid (s) | **85,3** | T5 |
| Temps de build v2 après modification de api/main.py (s) | **1,6** (pip `CACHED`) | T5 |
| Temps de build v2 après modification de requirements-api.txt (s) | **95,4** | T5 |
| Taille de l'image v3 (multi-étapes) | **619 Mo** (143 Mo) | T7 |
| Temps de build v3 (s) | 86,9 | T7 |
| Taille de l'image de l'interface (sentiment-ui:tp6) | 806 Mo (184 Mo) | T9 |

Couches les plus lourdes (`docker history`) :
- v1 : `RUN pip install` pèse 421 Mo ;
- v3 : `COPY /opt/venv` pèse 342 Mo ;
- base `python:3.12-slim` : environ 134 Mo (Debian 87,7 Mo, Python 41,4 Mo, divers).

Autres contrôles :

| Contrôle | Résultat observé |
|---|---|
| T6 : `GET /health` | `{"status":"OK","model":"tfidf-logreg (models/sentiment.joblib)"}`, HTTP 200 |
| T6 : `POST /predict` « Excellent produit je recommande vivement » | `{"label":"POSITIVE","score":0.6941,...}` |
| T6 : `docker exec api-tp6 id` | `uid=10001(appuser) gid=10001(appuser) groups=10001(appuser)` |
| T6 : HEALTHCHECK | `healthy` ; les logs contiennent `Modèle chargé depuis /models/sentiment.joblib` |
| T6, panne 1 (sans volume) | `FileNotFoundError: modèle absent : /models/sentiment.joblib ...` puis `Application startup failed. Exiting.`, code de sortie 3 |
| T6, panne 2 (uvicorn sur 127.0.0.1) | `curl` : code 52, réponse vide ; le conteneur est pourtant `Up (healthy)` |
| T7 : v3 | `/health` répond 200, état `healthy` |
| T8 : Compose, service api | `sentiment-app-api-1 ... Up 5 seconds (healthy) 0.0.0.0:8000->8000/tcp` |
| T9 : api + ui | deux services `(healthy)` ; `/_stcore/health` de Streamlit répond `ok` |
| T9 : expérience `MODEL_PATH: /models/absent.joblib` | `dependency failed to start: container sentiment-app-api-1 is unhealthy` ; `ui` reste `Created` |
| T10 : `UVICORN_LOG_LEVEL=warning` | `Container sentiment-app-api-1 Recreate` ; plus aucune ligne `GET /health ... 200 OK` dans les logs ; `env` montre `MODEL_PATH=/models/sentiment.joblib` et `UVICORN_LOG_LEVEL=warning` |
| T11 : profil tracking | MLflow absent du premier `ps` ; code HTTP 200 sur le port 5000 ; volume `sentiment-app_mlflow-data` conservé après `down` |
| T12 : `pytest -q` | **150 passed, 1 skipped** (dont les 20 tests de conformité du kit) |

**Prédiction faite avant l'expérience du T9.** `ui` ne devrait jamais démarrer. Avec `condition: service_healthy`, Compose attend que l'API soit saine, et une API sans modèle ne l'est jamais. Observé : `ui` est resté à l'état `Created`.

## 2. Test de réception

Sortie de `python scripts/smoke_test.py` (contrôle T12) :

```
== Test de réception TP6 ==
1) Démarrage : docker compose up -d --wait --wait-timeout 180 --build
  [OK    ] docker compose up --wait (services healthy)
2) API
  [OK    ] GET /health répond 200 (code 200)
  [OK    ] l'API annonce son modèle ({"status":"OK","model":"tfidf-logreg (models/sentiment.joblib)"})
  [OK    ] POST /predict avis positif (pas NEGATIVE) ({"label":"POSITIVE","score":0.777,"text":"Livraison rapide, produit conforme, tr)
  [OK    ] POST /predict avis négatif (pas POSITIVE) ({"label":"NEGATIVE","score":0.7465,"text":"Produit cassé et service injoignable,)
  [OK    ] POST /predict texte vide refusé (422) (code 422)
3) Interface
  [OK    ] Streamlit répond (/_stcore/health) (code 200)
4) Hygiène de l'image
  [OK    ] l'API ne tourne pas en root (uid 10001)
  [OK    ] aucun .env dans l'image

5) Arrêt : docker compose down

Résultat : 9/9 vérifications réussies
```

## 3. Réponses aux questions

**Q1. Cache.**
Docker construit l'image couche par couche, et chaque couche est mise en cache. Une couche est réutilisée seulement si son instruction et ses entrées n'ont pas changé. Pour un `COPY`, les entrées sont l'empreinte des fichiers copiés. Dès qu'une couche est invalidée, toutes les couches suivantes sont reconstruites.

Dans la v1, `COPY . .` précède `RUN pip install`. Modifier un commentaire de `api/main.py` change donc l'empreinte de la copie, et l'installation des dépendances est rejouée : 103,9 s, contre 1,1 s quand rien ne change.

Dans la v2, l'ordre est `COPY requirements-api.txt`, puis `RUN pip install`, puis `COPY api`. La même modification n'invalide que la dernière couche : 1,6 s, et le journal montre `RUN pip install ...` suivi de `CACHED`.

Si l'on modifie `requirements-api.txt` dans la v2, c'est la couche `COPY requirements-api.txt` qui change. L'installation est rejouée, comme il se doit : 95,4 s, soit l'ordre du build à froid (85,3 s).

**Q2. Réseau.**
(a) Dans un conteneur, `127.0.0.1` désigne l'interface de bouclage du conteneur lui-même. La publication `-p 8001:8000` fait suivre le trafic de l'hôte vers l'interface réseau du conteneur (adresse 172.x), pas vers son bouclage. Un uvicorn lié à `127.0.0.1` n'y écoute donc pas. Observé (panne 2) : `curl` renvoie une réponse vide (code 52), alors que le conteneur est `Up (healthy)`. Le HEALTHCHECK, lui, s'exécute dans le conteneur, donc il joint `127.0.0.1` sans problème. `0.0.0.0` fait écouter uvicorn sur toutes les interfaces. Sur le poste, `127.0.0.1` suffit parce que le client et le serveur sont sur la même machine.

(b) Dans le conteneur `ui`, `localhost` désigne le conteneur `ui` lui-même, où aucune API n'écoute. Compose place les services sur le réseau `backend` et y fournit un DNS : le nom du service `api` se résout en l'adresse du conteneur de l'API. D'où `API_URL: http://api:8000`. Observé : `ui` est `healthy`, et le test de réception joint Streamlit (`/_stcore/health`, code 200).

**Q3. Multi-étapes.**
Non, la v3 n'est pas plus petite : 619 Mo contre 602 Mo pour la v2, soit 17 Mo de plus (143 Mo contre 139 Mo compressés). L'essentiel de l'image vient des dépendances Python, 342 Mo pour `/opt/venv` (scikit-learn, scipy, numpy, uvicorn[standard]), et de l'image de base, environ 134 Mo. Le code de l'API ne pèse que 57 ko.

Les deux étapes ne retirent rien ici, car toutes nos dépendances arrivent sous forme de roues précompilées : l'étape `builder` n'a installé aucun outil de compilation à jeter. Le léger surcoût vient de l'environnement virtuel, qui embarque sa propre copie de pip et de setuptools en plus de celle de l'image de base.

La construction en deux étapes réduit fortement la taille quand la construction exige des outils inutiles à l'exécution. Exemples : un compilateur et des en-têtes (`build-essential`, `gcc`, `libpq-dev`) pour compiler une dépendance sans roue, un JDK pour compiler du Java alors qu'un JRE suffit à l'exécution, ou Node.js pour produire des fichiers statiques. La première étape compile, et la seconde ne récupère que le résultat.

**Q4. Modèle.**
Avantages du volume :
- on remplace le modèle (réentraînement, `dvc pull`) sans reconstruire ni redéployer l'image : il suffit de redémarrer le conteneur ;
- l'image reste générique et plus légère, et le modèle reste versionné à part avec DVC, sans gonfler le registre d'images.

Inconvénients :
- l'image ne suffit plus à elle seule : sans volume, l'API refuse de démarrer (panne 1 : `FileNotFoundError`, code de sortie 3). Il faut distribuer le modèle à côté, et le dossier `./models` doit exister sur l'hôte ;
- rien ne garantit que le modèle monté correspond au code et à la version de scikit-learn de l'image : un `.joblib` produit avec une autre version peut échouer au chargement.

On préfère embarquer le modèle dans l'image pour un déploiement sur plusieurs serveurs ou sur un orchestrateur (Kubernetes, Cloud Run, mise à l'échelle automatique). L'image devient alors un artefact unique et immuable : son étiquette identifie à la fois le code et le modèle, et un retour arrière remet les deux ensemble.

**Q5. Hygiène et secrets.**
Deux risques observés au T3, sur le build v1 sans `.dockerignore` :
- **Fuite de secrets.** `.env` était copié dans l'image (`ls -a /app` le montrait), avec les clés `API_KEYS`. Quiconque obtient l'image, par exemple depuis un registre, lit les clés. Le dossier `.git` y était aussi, donc tout l'historique, y compris un secret commité puis supprimé.
- **Image et build démesurés.** 4,53 Go de contexte envoyés en 940 s, un build de 21 minutes et une image de 7,07 Go, à cause de `.venv` (torch), `venv`, `mlops/.venv` et `.git`. S'y ajoutaient le modèle et les données, qui n'ont rien à faire dans l'image.

Pour une clé d'un service externe, on la fournit à l'exécution, jamais à la construction. C'est ce que nous faisons déjà pour `API_KEYS` : la valeur est dans `.env`, ignoré par Git et par `.dockerignore`, et `env_file: .env` l'injecte dans le conteneur. Le journal le montre : 0 clé avec un `docker run` sans `env_file`, 2 clés avec Compose. Une variante plus sûre est le secret Compose (`secrets:`), monté en fichier dans `/run/secrets/` et invisible dans `docker inspect`. En production, on utilise le gestionnaire de secrets de l'orchestrateur (Kubernetes Secrets, Vault). Jamais de `ENV` ni d'`ARG` dans le Dockerfile : la valeur resterait lisible par `docker history` et `docker inspect`. Si un secret est nécessaire pendant le build, on utilise `docker build --secret`.

## 4. Difficultés rencontrées

| Symptôme (message exact) | Cause | Correction |
|---|---|---|
| Build v1 sans `.dockerignore` : `transferring context: 4.53GB 939.8s`, build de 1 259,9 s | Le contexte contient `.venv` (torch), `venv`, `mlops/.venv`, `.git` | `.dockerignore` : contexte ramené à 141,88 ko |
| Repéré en relisant le kit, avant le premier build : `.venv` dans `.dockerignore` n'exclut que le dossier de la racine | Les motifs de `.dockerignore` sont relatifs à la racine du contexte : `mlops/.venv` serait envoyé | Ajout de `**/.venv` et de `mlops/` |
| Repéré en relisant le code, avant le premier build : `requirements-api.txt` du kit ne contient pas `python-dotenv` | `api/main.py` et `ui/client.py` importent `dotenv` : le démarrage échouerait sur `ModuleNotFoundError` | Ajout de `python-dotenv` aux deux fichiers, et de `numpy==1.26.*`, la version de l'entraînement du modèle |
| `COPY api ./api` ne suffit pas | `api/model.py` importe `src/predict.py` | `COPY src/predict.py ./src/predict.py` avant `COPY api` |
| `WARNING Aucune clé dans API_KEYS` au T6 | `docker run` sans `--env-file` : le conteneur ne connaît pas `.env` (exclu de l'image, à juste titre) | Normal pour `/health` et `/predict` ; Compose charge `.env` avec `env_file` (2 clés) |
| Panne 2 : conteneur `Up (healthy)` mais `curl` code 52 | Le HEALTHCHECK s'exécute dans le conteneur, où `127.0.0.1` répond | `--host 0.0.0.0` (voir Q2) |
| Accents illisibles (`Ã©`, `├®`) dans la console PowerShell 5.1 | PowerShell 5.1 décode la sortie UTF-8 de Python avec la page de code OEM | Sans effet sur l'API ; journal réencodé en UTF-8 |
| Contexte avec `.dockerignore` : 141,88 ko au lieu des 1,35 ko de l'énoncé | Notre dépôt garde à la racine `src/`, `ui/`, `scripts/`, `.github/`, `requirements.lock`... | Acceptable (quelques centaines de ko) ; on pourrait exclure aussi `.github/`, `.vscode/` et `scripts/` |

## 5. Extension (facultative)

Non réalisée.

## 6. Répartition du travail

| Membre | Contributions |
|---|---|
| Ilyas Errifay | `MODEL_PATH`, Dockerfile v1 à v3, `.dockerignore`, `docker-compose.yml`, script de mesures, mesures sur son poste, rapport |
| Othman Raji | Aucune contribution au TP6 : injoignable le jour du rendu (13 décembre 2026) |
