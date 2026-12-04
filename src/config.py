"""Caminhos e constantes do projeto."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

RAW_DIR = ROOT / "data" / "raw"
DB_PATH = ROOT / "data" / "olist.db"
SQL_DIR = ROOT / "sql"

SEED = 42
