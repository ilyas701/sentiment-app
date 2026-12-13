"""Fixtures communes : données préparées une fois, suivi MLflow isolé pour chaque test."""

import sys
from pathlib import Path

import mlflow
import pytest

RACINE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(RACINE / "src"))

import make_demo  # noqa: E402
import prepare  # noqa: E402
import train  # noqa: E402


@pytest.fixture(autouse=True)
def suivi_isole(tmp_path, monkeypatch):
    """Chaque test écrit ses runs dans une base SQLite temporaire, jamais dans mlflow.db."""
    monkeypatch.chdir(tmp_path)  # les artefacts MLflow partent aussi dans tmp_path
    precedent = mlflow.get_tracking_uri()
    mlflow.set_tracking_uri(f"sqlite:///{(tmp_path / 'mlflow.db').as_posix()}")
    yield
    while mlflow.active_run():
        mlflow.end_run()
    mlflow.set_tracking_uri(precedent)


@pytest.fixture(scope="session")
def donnees_preparees(tmp_path_factory) -> Path:
    """Génère le jeu de démonstration et le découpe comme l'étape prepare (seed 42, test 0,25)."""
    import pandas as pd

    dossier = tmp_path_factory.mktemp("prepared")
    df = pd.DataFrame(make_demo.generer(), columns=["review", "label"])
    jeu_train, jeu_test = prepare.preparer(df, test_size=0.25, seed=42)
    jeu_train.to_csv(dossier / "train.csv", index=False)
    jeu_test.to_csv(dossier / "test.csv", index=False)
    return dossier


@pytest.fixture
def projet(tmp_path, monkeypatch, donnees_preparees) -> Path:
    """Redirige les entrées et sorties de src/train.py vers des dossiers temporaires."""
    modeles = tmp_path / "models"
    monkeypatch.setattr(train, "DONNEES", donnees_preparees)
    monkeypatch.setattr(train, "MODELES", modeles)
    return modeles


@pytest.fixture(scope="session")
def modele_local(donnees_preparees):
    """Un modèle de référence (ngram_max 2, min_df 2), entraîné une seule fois."""
    import pandas as pd

    jeu_train = pd.read_csv(donnees_preparees / "train.csv")
    jeu_test = pd.read_csv(donnees_preparees / "test.csv")
    modele, _ = train.entrainer(jeu_train, jeu_test, ngram_max=2, min_df=2, seed=42)
    return modele
