"""Promotion : enregistre le meilleur run dans le registre si son F1 atteint le seuil.

Utilisation : python src/promote.py
Code de retour 0 si le modèle est promu, 1 s'il est refusé.
"""

import sys
from pathlib import Path

import mlflow
import yaml
from mlflow.tracking import MlflowClient

RACINE = Path(__file__).resolve().parent.parent
EXPERIENCE = "sentiment-app"
NOM_MODELE = "sentiment"
ALIAS = "champion"


def promouvoir(min_f1: float, experience: str = EXPERIENCE) -> tuple[bool, str]:
    """Cherche le meilleur run terminé ; le promeut s'il atteint min_f1."""
    client = MlflowClient()
    exp = client.get_experiment_by_name(experience)
    if exp is None:
        return False, f"Refusé : aucune expérience nommée {experience}"

    runs = client.search_runs(
        [exp.experiment_id],
        filter_string="attributes.status = 'FINISHED'",
        order_by=["metrics.f1_macro DESC"],
        max_results=1,
    )
    if not runs:
        return False, "Refusé : aucun run terminé"
    meilleur = runs[0]
    run_id, f1 = meilleur.info.run_id, meilleur.data.metrics["f1_macro"]

    if f1 < min_f1:
        return False, f"Refusé : F1 {f1:.4f} < seuil {min_f1} (run {run_id})"
    version = mlflow.register_model(f"runs:/{run_id}/model", NOM_MODELE)
    client.set_registered_model_alias(NOM_MODELE, ALIAS, version.version)
    return True, f"Promu : version {version.version} (F1 {f1:.4f}, run {run_id})"


def main() -> None:
    with (RACINE / "params.yaml").open(encoding="utf-8") as f:
        min_f1 = yaml.safe_load(f)["promote"]["min_f1"]
    promu, message = promouvoir(min_f1)
    print(message)
    sys.exit(0 if promu else 1)


if __name__ == "__main__":
    main()