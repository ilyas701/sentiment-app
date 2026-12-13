"""Le suivi MLflow de src/train.py : run, paramètres, métrique, modèle, option --ngram-max."""

import json

import mlflow
import mlflow.sklearn
from mlflow.tracking import MlflowClient

import train


def _dernier_run():
    client = MlflowClient()
    exp = client.get_experiment_by_name(train.EXPERIENCE)
    assert exp is not None, "l'expérience sentiment-app doit exister"
    return client.search_runs([exp.experiment_id], order_by=["attributes.start_time DESC"])[0]


def test_run_termine_dans_l_experience(projet):
    train.main([])
    run = _dernier_run()
    assert run.info.status == "FINISHED"
    assert run.info.run_name == "tfidf-logreg-ngram2"


def test_parametres_journalises(projet):
    train.main([])
    assert _dernier_run().data.params == {"ngram_max": "2", "min_df": "2", "seed": "42"}


def test_metrique_egale_au_fichier(projet):
    train.main([])
    f1_fichier = json.loads((projet / "metrics.json").read_text())["f1_macro"]
    f1_run = _dernier_run().data.metrics["f1_macro"]
    assert round(f1_run, 4) == f1_fichier


def test_modele_et_artefact_rechargeables(projet):
    train.main([])
    run = _dernier_run()
    artefacts = [a.path for a in MlflowClient().list_artifacts(run.info.run_id)]
    assert "metrics.json" in artefacts
    modele = mlflow.sklearn.load_model(f"runs:/{run.info.run_id}/model")
    assert list(modele.predict(["le film est excellent"])) == ["positif"]


def test_option_ngram_max(projet):
    train.main(["--ngram-max", "3"])
    run = _dernier_run()
    assert run.data.params["ngram_max"] == "3"
    assert run.info.run_name == "tfidf-logreg-ngram3"
