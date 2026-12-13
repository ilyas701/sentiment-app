"""T3, à faire : cinq phrases du binôme, avec la prédiction écrite AVANT la mesure.

Prédiction : la paire la plus proche sera (0, 1), deux reformulations du lancement de l'API sans mot
commun important ; puis (2, 3), la même idée sur DVC ; la phrase 4 (football) restera la plus loin de
toutes, mais sans tomber à 0.
"""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from rag.index import Embedder  # noqa: E402

PHRASES = [
    "Comment lancer l'API FastAPI avec uvicorn ?",          # 0 : idée A
    "Démarrer le serveur web qui classe les avis",          # 1 : idée A, reformulée
    "Versionner le jeu de données avec DVC",                # 2 : idée B
    "dvc push envoie les fichiers vers le stockage distant",  # 3 : idée B, en commande
    "Le match de football commence à vingt heures",         # 4 : hors sujet
]
emb = Embedder()
E = np.array(emb.encode(PHRASES))
np.set_printoptions(precision=2, suppress=True)
M = E @ E.T
print(M)
print()
for i, p in enumerate(PHRASES):
    print(f"  {i} : {p}")
paires = sorted(((M[i, j], i, j) for i in range(5) for j in range(i + 1, 5)), reverse=True)
print("\npaires de la plus proche à la plus éloignée :")
for s, i, j in paires:
    print(f"  ({i}, {j})  {s:.2f}")
