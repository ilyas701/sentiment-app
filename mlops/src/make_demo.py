"""Génère le jeu de démonstration du TP 5 : 290 avis en français, 3 classes.

Un avis positif contient un ou deux éloges, un avis négatif une ou deux critiques.
Les avis mixtes (un éloge et une critique) reçoivent le label neutre.
La graine fixe rend le fichier identique à chaque exécution.
"""

import csv
import random
from pathlib import Path

GRAINE = 42
EFFECTIFS = {"positif": 68, "negatif": 67, "neutre": 155}
SORTIE = Path(__file__).resolve().parent.parent / "data" / "demo_reviews.csv"

SUJETS = [  # tous masculins, pour que les accords restent justes
    "le film", "le service", "le repas", "le produit", "l'hôtel", "le livre",
    "le colis", "le logiciel", "le concert", "le personnel", "le séjour",
    "le scénario", "le chargeur", "le vendeur", "l'accueil", "le spectacle",
]
ELOGES = [
    "est excellent", "m'a beaucoup plu", "vaut le détour", "est une réussite",
    "dépasse mes attentes", "est parfait", "est remarquable", "est formidable",
    "mérite son prix", "est de grande qualité", "m'a agréablement surpris",
    "est irréprochable", "est vraiment top", "fonctionne à merveille",
    "est génial", "est impeccable", "est chaleureux", "est efficace", "est soigné",
    "est un vrai plaisir", "est au top", "est bluffant", "est réussi", "est splendide",
]
CRITIQUES = [
    "est décevant", "m'a beaucoup déçu", "ne vaut pas le prix", "laisse à désirer",
    "est une catastrophe", "est médiocre", "ne fonctionne pas", "est raté",
    "est franchement mauvais", "m'a énervé", "est à revoir", "est inacceptable",
    "est vraiment nul", "ne tient pas ses promesses", "est bâclé", "est lent",
    "est froid", "est pénible", "est bruyant", "est ennuyeux", "est fragile",
    "est hors de prix", "est désagréable", "est une perte de temps",
]
LIENS_MIXTES = [", mais ", ", par contre ", ", en revanche ", " ; hélas "]
FINS = ["", " Voilà mon avis.", " Testé ce mois-ci.", " Je donne mon ressenti."]


def _clause(rng: random.Random, jugements: list[str]) -> str:
    """Une proposition : un sujet suivi d'un jugement, par exemple « le film est excellent »."""
    return f"{rng.choice(SUJETS)} {rng.choice(jugements)}"


def generer(graine: int = GRAINE) -> list[tuple[str, str]]:
    """Renvoie la liste des (avis, label), sans doublon, toujours la même pour une graine donnée."""
    rng = random.Random(graine)
    avis: list[tuple[str, str]] = []
    vus: set[str] = set()
    for label, effectif in EFFECTIFS.items():
        compte = 0
        while compte < effectif:
            if label == "neutre":  # un éloge et une critique, dans un ordre aléatoire
                a, b = _clause(rng, ELOGES), _clause(rng, CRITIQUES)
                if rng.random() < 0.5:
                    a, b = b, a
                texte = a + rng.choice(LIENS_MIXTES) + b
            else:
                jugements = ELOGES if label == "positif" else CRITIQUES
                texte = _clause(rng, jugements)
                if rng.random() < 0.45:  # un second jugement de même sens
                    texte += " et " + _clause(rng, jugements)
            phrase = texte[0].upper() + texte[1:] + "." + rng.choice(FINS)
            if phrase not in vus:
                vus.add(phrase)
                avis.append((phrase, label))
                compte += 1
    rng.shuffle(avis)
    return avis


def main() -> None:
    """Écrit le CSV (colonnes review, label) dans data/demo_reviews.csv."""
    avis = generer()
    SORTIE.parent.mkdir(parents=True, exist_ok=True)
    with SORTIE.open("w", newline="", encoding="utf-8") as f:
        ecrivain = csv.writer(f)
        ecrivain.writerow(["review", "label"])
        ecrivain.writerows(avis)
    print(f"{len(avis)} avis écrits dans {SORTIE}")


if __name__ == "__main__":
    main()