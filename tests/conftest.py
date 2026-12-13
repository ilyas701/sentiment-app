import importlib.util
from pathlib import Path

import pytest

# TP7 : tests/test_rag.py demande les bibliothèques du RAG (chromadb, openai, sentence-transformers).
# La CI ne les installe pas : le fichier y est ignoré au lieu d'échouer à l'import.
_RAG = ("chromadb", "openai", "sentence_transformers")
collect_ignore = [] if all(importlib.util.find_spec(m) for m in _RAG) else ["test_rag.py"]

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture(scope="session")
def root() -> Path:
    return ROOT


@pytest.fixture(scope="session")
def cadrage_dir(root: Path) -> Path:
    return root / "docs" / "cadrage"
