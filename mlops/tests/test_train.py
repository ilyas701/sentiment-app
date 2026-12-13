"""L'étape train : pipeline, score, effet de ngram_max, fichiers de sortie."""

import json

import joblib
import pandas as pd
import pytest

import train


def _jeux(dossier):
    return pd.read_csv(dossier / "train.csv"), pd.read_csv(dossier / "test.csv")


def test_f1_entre_0_et_1(donnees_preparees):
    _, f1 = train.entrainer(*_jeux(donnees_preparees), ngram_max=2, min_df=2, seed=42)
    assert 0.0 <= f1 <= 1.0


def test_pipeline_reprend_les_parametres():
    modele = train.construire_pipeline(3, 2, 7)
    assert modele.named_steps["tfidf"].ngram_range == (1, 3)
    assert modele.named_steps["tfidf"].min_df == 2
    assert modele.named_steps["clf"].random_state == 7


def test_ngram_max_agrandit_le_vocabulaire(donnees_preparees):
    jeu_train, jeu_test = _jeux(donnees_preparees)
    tailles = []
    for n in (1, 2, 3):
        modele, _ = train.entrainer(jeu_train, jeu_test, ngram_max=n, min_df=2, seed=42)
        tailles.append(len(modele.named_steps["tfidf"].vocabulary_))
    assert tailles[0] < tailles[1] < tailles[2]


def test_entrainement_reproductible(donnees_preparees):
    _, f1_a = train.entrainer(*_jeux(donnees_preparees), ngram_max=2, min_df=2, seed=42)
    _, f1_b = train.entrainer(*_jeux(donnees_preparees), ngram_max=2, min_df=2, seed=42)
    assert f1_a == f1_b


def test_main_ecrit_modele_et_metriques(projet):
    train.main([])
    assert (projet / "sentiment.joblib").exists()
    metriques = json.loads((projet / "metrics.json").read_text())
    assert 0.0 <= metriques["f1_macro"] <= 1.0
    modele = joblib.load(projet / "sentiment.joblib")
    assert len(modele.predict(["le film est excellent"])) == 1


@pytest.mark.parametrize("valeur", [0, -1])
def test_ngram_max_inferieur_a_1_refuse(valeur):
    """Exercice de l'étape 9 : sans validation, construire_pipeline(0, 2, 42) passait sans erreur."""
    with pytest.raises(ValueError, match="ngram_max"):
        train.construire_pipeline(valeur, 2, 42)
