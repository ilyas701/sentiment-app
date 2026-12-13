"""TP6 : le modèle se charge depuis un autre fichier que models/sentiment.joblib.

Complète le test de conformité du kit (MODEL_PATH lu dans l'environnement) en couvrant
load_model(path), le chemin donné à l'appel.
"""
import shutil
from pathlib import Path

import pytest

MODELE = Path(__file__).resolve().parents[1] / "models" / "sentiment.joblib"
pytestmark = pytest.mark.skipif(not MODELE.exists(), reason="modèle non produit : python src/train.py")


def test_load_model_avec_un_chemin(monkeypatch, tmp_path, caplog):
    import predict as module_predict
    from api.model import load_model

    copie = tmp_path / "autre.joblib"
    shutil.copy(MODELE, copie)
    monkeypatch.setattr(module_predict, "MODELE", module_predict.MODELE)  # restauré après le test
    try:
        with caplog.at_level("INFO", logger="uvicorn.error"):
            clf = load_model(copie)
        assert module_predict.MODELE == copie
        assert clf.predict("Livraison rapide, très satisfait")["label"] in {"POSITIVE", "INDETERMINE"}
        assert f"Modèle chargé depuis {copie}" in caplog.text
    finally:
        module_predict.charger_modele.cache_clear()


def test_modele_absent_message_clair(monkeypatch, tmp_path):
    import predict as module_predict

    monkeypatch.setattr(module_predict, "MODELE", tmp_path / "absent.joblib")
    module_predict.charger_modele.cache_clear()
    try:
        with pytest.raises(FileNotFoundError, match="absent.joblib"):
            module_predict.charger_modele()
    finally:
        module_predict.charger_modele.cache_clear()
