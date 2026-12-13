"""Étape train : entraîne TF-IDF + régression logistique et journalise le run dans MLflow.

Utilisation : python src/train.py [--ngram-max N]
Lit params.yaml (section train) et data/prepared/.
Écrit models/sentiment.joblib et models/metrics.json.
"""

import argparse
import json
from pathlib import Path

import joblib
import mlflow
import mlflow.sklearn
import pandas as pd
import yaml
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import f1_score
from sklearn.pipeline import Pipeline

RACINE = Path(__file__).resolve().parent.parent
DONNEES = RACINE / "data" / "prepared"
MODELES = RACINE / "models"
EXPERIENCE = "sentiment-app"


def construire_pipeline(ngram_max: int, min_df: int, seed: int) -> Pipeline:
    """TF-IDF (mots et groupes de 1 à ngram_max mots) suivi d'une régression logistique."""
    if ngram_max < 1:  # exercice de l'étape 9 : sans ce test, ngram_range=(1, 0) passe sans erreur
        raise ValueError(f"ngram_max doit valoir au moins 1 (reçu : {ngram_max})")
    return Pipeline([
        ("tfidf", TfidfVectorizer(ngram_range=(1, ngram_max), min_df=min_df, sublinear_tf=True)),
        ("clf", LogisticRegression(max_iter=1000, class_weight="balanced", random_state=seed)),
    ])


def entrainer(train: pd.DataFrame, test: pd.DataFrame,
              ngram_max: int, min_df: int, seed: int) -> tuple[Pipeline, float]:
    """Entraîne sur train et renvoie le modèle et son F1 macro sur test."""
    modele = construire_pipeline(ngram_max, min_df, seed)
    modele.fit(train["review"], train["label"])
    f1 = f1_score(test["label"], modele.predict(test["review"]), average="macro")
    return modele, float(f1)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description="Entraîne le modèle de sentiment.")
    parser.add_argument("--ngram-max", type=int, default=None,
                        help="remplace train.ngram_max de params.yaml")
    args = parser.parse_args(argv)

    with (RACINE / "params.yaml").open(encoding="utf-8") as f:
        params = yaml.safe_load(f)["train"]
    ngram_max = args.ngram_max if args.ngram_max is not None else params["ngram_max"]
    min_df, seed = params["min_df"], params["seed"]

    train = pd.read_csv(DONNEES / "train.csv")
    test = pd.read_csv(DONNEES / "test.csv")
    modele, f1 = entrainer(train, test, ngram_max, min_df, seed)

    MODELES.mkdir(exist_ok=True)
    joblib.dump(modele, MODELES / "sentiment.joblib")
    (MODELES / "metrics.json").write_text(json.dumps({"f1_macro": round(f1, 4)}, indent=2))

    mlflow.set_experiment(EXPERIENCE)
    with mlflow.start_run(run_name=f"tfidf-logreg-ngram{ngram_max}") as run:
        mlflow.log_param("ngram_max", ngram_max)
        mlflow.log_param("min_df", min_df)
        mlflow.log_param("seed", seed)
        mlflow.log_metric("f1_macro", f1)
        mlflow.log_artifact(str(MODELES / "metrics.json"))
        exemple = train["review"].head(3).to_numpy(dtype=str)  # sert à décrire l'entrée attendue
        mlflow.sklearn.log_model(modele, name="model", input_example=exemple)
    print(f"F1 macro (test) : {f1:.4f} | run MLflow : {run.info.run_id}")


if __name__ == "__main__":
    main()