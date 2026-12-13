"""La promotion : meilleur run enregistré avec l'alias champion, ou refus sous le seuil."""

from mlflow.tracking import MlflowClient

import promote
import train


def _deux_runs():
    """Deux runs : ngram_max 1 et 3. Renvoie {run_id: f1}."""
    train.main(["--ngram-max", "1"])
    train.main(["--ngram-max", "3"])
    client = MlflowClient()
    exp = client.get_experiment_by_name(train.EXPERIENCE)
    return {r.info.run_id: r.data.metrics["f1_macro"] for r in client.search_runs([exp.experiment_id])}


def test_promotion_acceptee_pose_l_alias(projet):
    scores = _deux_runs()
    promu, message = promote.promouvoir(min_f1=0.5)
    assert promu and message.startswith("Promu : version 1")
    version = MlflowClient().get_model_version_by_alias(promote.NOM_MODELE, promote.ALIAS)
    assert str(version.version) == "1"
    assert version.run_id == max(scores, key=scores.get)  # le meilleur F1 est retenu


def test_refus_sous_le_seuil_sans_alias(projet):
    _deux_runs()
    promu, message = promote.promouvoir(min_f1=0.999)
    assert not promu and message.startswith("Refusé : F1")
    assert MlflowClient().search_registered_models() == []


def test_refus_sans_experience():
    promu, message = promote.promouvoir(min_f1=0.5, experience="inexistante")
    assert not promu and "aucune expérience" in message
