"""Étape prepare : nettoie les avis, retire les vides et les doublons, puis découpe.

Utilisation : python src/prepare.py data/demo_reviews.csv
Écrit data/prepared/train.csv et data/prepared/test.csv.
"""

import sys
from pathlib import Path

import pandas as pd
import yaml
from sklearn.model_selection import train_test_split

RACINE = Path(__file__).resolve().parent.parent
SORTIE = RACINE / "data" / "prepared"


def nettoyer(texte: object) -> str:
    """Met le texte en minuscules et remplace les espaces multiples par un seul."""
    if not isinstance(texte, str):
        return ""
    return " ".join(texte.lower().split())


def preparer(df: pd.DataFrame, test_size: float, seed: int) -> tuple[pd.DataFrame, pd.DataFrame]:
    """Nettoie, retire vides et doublons, puis découpe en train et test de façon stratifiée."""
    df = df.copy()
    df["review"] = df["review"].map(nettoyer)
    df = df[df["review"] != ""]
    df = df.drop_duplicates(subset="review")
    train, test = train_test_split(
        df, test_size=test_size, random_state=seed, stratify=df["label"]
    )
    return train.reset_index(drop=True), test.reset_index(drop=True)


def main(argv: list[str] | None = None) -> None:
    argv = sys.argv[1:] if argv is None else argv
    source = Path(argv[0]) if argv else RACINE / "data" / "demo_reviews.csv"
    with (RACINE / "params.yaml").open(encoding="utf-8") as f:
        params = yaml.safe_load(f)["prepare"]
    train, test = preparer(pd.read_csv(source), params["test_size"], params["seed"])
    SORTIE.mkdir(parents=True, exist_ok=True)
    train.to_csv(SORTIE / "train.csv", index=False)
    test.to_csv(SORTIE / "test.csv", index=False)
    print(f"train : {len(train)} avis, test : {len(test)} avis -> data/prepared")


if __name__ == "__main__":
    main()