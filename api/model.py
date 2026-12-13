"""Raccord entre l'API et le modèle entraîné par src/train.py (TP 1).

L'API n'entraîne rien et ne connaît pas scikit-learn : elle appelle la fonction
predict() de src/predict.py, qui charge models/sentiment.joblib une seule fois.
"""
import logging
import os
import sys
from pathlib import Path
from typing import TypedDict

from api.schemas import Label

RACINE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RACINE / "src"))
import predict as _module_predict  # noqa: E402
from predict import charger_modele  # noqa: E402  (fonctions de src/predict.py)
from predict import predict as _predict  # noqa: E402

# TP 6 : la configuration vient de l'environnement (principe des 12 facteurs). Dans le conteneur,
# MODEL_PATH vaut /models/sentiment.joblib ; sur le poste, rien ne change.
MODEL_PATH = Path(os.getenv("MODEL_PATH", str(RACINE / "models" / "sentiment.joblib")))
logger = logging.getLogger("uvicorn.error")  # même format que les journaux d'uvicorn dans docker logs

# Seuil d'abstention, choisi par le binôme avec src/courbe_seuil.py (docs/semaine4.md) : à 0,65, l'API
# répond à 41 avis sur 58 (71 %), avec 1 erreur au lieu de 7 ; les 17 autres vont à un humain.
# À 0,60 (valeur du manuel), l'avis « Le design est joli mais… » (score 0,61) du jeu d'or devient une erreur franche.
SEUIL_ABSTENTION = 0.65
# Étiquettes du modèle -> étiquettes du contrat : une correspondance explicite, vérifiée au démarrage
CORRESPONDANCE: dict[str, Label] = {"positive": "POSITIVE", "negative": "NEGATIVE"}


class Prediction(TypedDict):
    label: Label
    score: float
    text: str


class SentimentClassifier:
    """Enveloppe du modèle avec l'interface attendue par l'API."""

    model_name = "tfidf-logreg (models/sentiment.joblib)"

    def __init__(self) -> None:
        modele = charger_modele()  # FileNotFoundError si le joblib manque : on ne démarre pas
        inconnues = {str(c) for c in modele.classes_} - set(CORRESPONDANCE)
        if inconnues:  # un modèle réentraîné sur d'autres étiquettes casserait le contrat
            raise ValueError(f"classes inconnues du contrat : {sorted(inconnues)}")

    def predict(self, text: str) -> Prediction:
        """Renvoie l'étiquette du contrat, ou INDETERMINE quand le modèle hésite."""
        r = _predict(text)
        label: Label = "INDETERMINE" if r["score"] < SEUIL_ABSTENTION else CORRESPONDANCE[r["label"]]
        return {"label": label, "score": r["score"], "text": text[:100]}


def load_model(path: Path | None = None) -> SentimentClassifier:
    """Construit le classifier. Le fichier vient de path, sinon de MODEL_PATH.

    None par défaut : la valeur est lue à l'appel, pas une fois pour toutes à l'import.
    """
    if path is not None:  # un autre fichier que celui de l'environnement : src/predict.py doit le relire
        _module_predict.MODELE = Path(path)
        _module_predict.charger_modele.cache_clear()
    classifier = SentimentClassifier()
    logger.info("Modèle chargé depuis %s", _module_predict.MODELE)
    return classifier
