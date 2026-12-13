"""Le jeu de démonstration : taille, labels, unicité, reproductibilité."""

import make_demo


def test_290_avis():
    assert len(make_demo.generer()) == 290


def test_labels_autorises_et_effectifs():
    avis = make_demo.generer()
    labels = [label for _, label in avis]
    assert set(labels) == {"positif", "negatif", "neutre"}
    for label, effectif in make_demo.EFFECTIFS.items():
        assert labels.count(label) == effectif


def test_avis_uniques():
    textes = [texte for texte, _ in make_demo.generer()]
    assert len(set(textes)) == len(textes)


def test_reproductible():
    assert make_demo.generer() == make_demo.generer()
    assert make_demo.generer(1) != make_demo.generer(2)
