"""Prédiction : donne une étiquette de sentiment à un ou plusieurs avis.

Utilisation :
  python src/predict.py "avis 1" "avis 2"         modèle local (models/sentiment.joblib)
  python src/predict.py --registre "avis 1"       modèle servi par le registre MLflow
"""

import argparse
from pathlib import Path

import joblib
import numpy as np

RACINE = Path(__file__).resolve().parent.parent
MODELE_LOCAL = RACINE / "models" / "sentiment.joblib"
URI_REGISTRE = "models:/sentiment@champion"  # l'alias décide de la version servie


def charger(chemin: Path = MODELE_LOCAL):
    """Charge le pipeline scikit-learn écrit par src/train.py."""
    return joblib.load(chemin)


def charger_registre(uri: str = URI_REGISTRE):
    """Charge le modèle désigné par l'alias champion du registre MLflow."""
    import mlflow.pyfunc  # import tardif : le mode local n'a pas besoin de MLflow

    return mlflow.pyfunc.load_model(uri)


def predire(modele, avis: list[str]) -> list[str]:
    """Renvoie une étiquette (positif, negatif ou neutre) par avis, dans le même ordre."""
    return [str(etiquette) for etiquette in modele.predict(np.array(avis, dtype=str))]


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description="Prédit le sentiment d'un ou plusieurs avis.")
    parser.add_argument("avis", nargs="+", help="un ou plusieurs avis, entre guillemets")
    parser.add_argument("--registre", action="store_true",
                        help=f"utiliser le modèle du registre ({URI_REGISTRE})")
    args = parser.parse_args(argv)

    modele = charger_registre() if args.registre else charger()
    for etiquette, texte in zip(predire(modele, args.avis), args.avis, strict=True):
        print(f"{etiquette:8} {texte}")


if __name__ == "__main__":
    main()
