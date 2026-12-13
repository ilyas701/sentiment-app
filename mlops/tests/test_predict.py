"""La prédiction : une étiquette par avis, probabilités orientées, chargement par le registre."""

import numpy as np

import predict
import promote
import train

POSITIF = "Le film est excellent, je recommande."
NEGATIF = "Le service est une catastrophe et le produit ne fonctionne pas."


def test_une_etiquette_par_avis(modele_local):
    etiquettes = predict.predire(modele_local, [POSITIF, NEGATIF, "Le repas est parfait."])
    assert len(etiquettes) == 3
    assert set(etiquettes) <= {"positif", "negatif", "neutre"}


def test_orientation_des_probabilites(modele_local):
    classes = list(modele_local.classes_)
    proba = modele_local.predict_proba(np.array([POSITIF, NEGATIF]))
    pos, neg = classes.index("positif"), classes.index("negatif")
    assert proba[0, pos] > proba[0, neg]  # l'avis positif penche vers positif
    assert proba[1, neg] > proba[1, pos]  # l'avis négatif penche vers négatif


def test_registre_donne_le_meme_resultat_que_le_local(projet, capsys):
    train.main([])
    assert promote.promouvoir(min_f1=0.5)[0]
    local = predict.predire(predict.charger(projet / "sentiment.joblib"), [POSITIF, NEGATIF])
    registre = predict.predire(predict.charger_registre(), [POSITIF, NEGATIF])
    assert local == registre
    capsys.readouterr()  # oublie la sortie de train.main
    predict.main(["--registre", POSITIF])
    assert capsys.readouterr().out.split()[0] == registre[0]
