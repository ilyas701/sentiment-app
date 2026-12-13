"""Cohérence entre dvc.yaml, params.yaml, MLproject et python_env.yaml."""

from pathlib import Path

import yaml

RACINE = Path(__file__).resolve().parent.parent


def _yaml(nom: str) -> dict:
    return yaml.safe_load((RACINE / nom).read_text(encoding="utf-8"))


def test_parametres_du_pipeline_definis_dans_params():
    params = _yaml("params.yaml")
    for etape in _yaml("dvc.yaml")["stages"].values():
        for cle in etape.get("params", []):
            section, nom = cle.split(".")
            assert nom in params[section], f"{cle} absent de params.yaml"


def test_dependances_du_pipeline_presentes():
    for etape in _yaml("dvc.yaml")["stages"].values():
        for dep in etape["deps"]:
            if dep.startswith("src/"):
                assert (RACINE / dep).exists(), f"{dep} introuvable"
    etapes = _yaml("dvc.yaml")["stages"]
    assert "data/prepared" in etapes["prepare"]["outs"]
    assert "data/prepared" in etapes["train"]["deps"]  # train vient après prepare


def test_mlproject_aligne_sur_params():
    mlproject = _yaml("MLproject")
    point = mlproject["entry_points"]["train"]
    assert point["parameters"]["ngram_max"]["default"] == _yaml("params.yaml")["train"]["ngram_max"]
    assert "src/train.py --ngram-max {ngram_max}" in point["command"]
    assert mlproject["python_env"] == "python_env.yaml"


def test_python_env_reprend_les_dependances():
    env = _yaml("python_env.yaml")
    assert str(env["python"]).startswith("3.")
    assert "-r requirements.txt" in env["dependencies"]
    assert 0 < _yaml("params.yaml")["promote"]["min_f1"] <= 1
