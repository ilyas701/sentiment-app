"""L'étape prepare : nettoyage, retrait des vides et des doublons, découpage stratifié."""

import pandas as pd

import prepare


def _jeu() -> pd.DataFrame:
    lignes = [(f"avis positif numéro {i}", "positif") for i in range(20)]
    lignes += [(f"avis négatif numéro {i}", "negatif") for i in range(20)]
    lignes += [("  AVIS   Positif numéro 0 ", "positif"), ("   ", "neutre"), (None, "neutre")]
    return pd.DataFrame(lignes, columns=["review", "label"])


def test_nettoyer_minuscules_et_espaces():
    assert prepare.nettoyer("  Le FILM   est\tBIEN ") == "le film est bien"


def test_nettoyer_valeur_non_texte():
    assert prepare.nettoyer(None) == ""
    assert prepare.nettoyer(float("nan")) == ""


def test_retire_vides_et_doublons():
    train, test = prepare.preparer(_jeu(), test_size=0.25, seed=42)
    tout = pd.concat([train, test])
    assert len(tout) == 40  # 43 lignes moins un doublon (après nettoyage) et deux vides
    assert (tout["review"] != "").all()
    assert tout["review"].is_unique


def test_decoupage_sans_recouvrement():
    train, test = prepare.preparer(_jeu(), test_size=0.25, seed=42)
    assert len(test) == 10 and len(train) == 30
    assert set(train["review"]).isdisjoint(test["review"])


def test_decoupage_stratifie():
    train, test = prepare.preparer(_jeu(), test_size=0.25, seed=42)
    assert test["label"].value_counts().to_dict() == {"positif": 5, "negatif": 5}
    assert train["label"].value_counts().to_dict() == {"positif": 15, "negatif": 15}
