"""Carga dos CSVs do Olist em um banco SQLite (data/olist.db).

Uso (a partir da raiz do projeto):
    python src/data_loader.py

Etapas:
    1. Recria as tabelas a partir de sql/00_schema.sql (idempotente).
    2. Lê os CSVs de data/raw/ e aplica os tratamentos decididos em
       notebooks/01_validacao_dados.ipynb.
    3. Insere as tabelas (pais antes de filhas) com as FKs ativas.
    4. Executa sql/01_validacao_carga.sql e compara as contagens com os CSVs.
"""

import re
import sqlite3

import pandas as pd

from config import DB_PATH, RAW_DIR, SQL_DIR

ARQUIVOS = {
    "category_translation": "product_category_name_translation.csv",
    "geolocation": "olist_geolocation_dataset.csv",
    "customers": "olist_customers_dataset.csv",
    "sellers": "olist_sellers_dataset.csv",
    "products": "olist_products_dataset.csv",
    "orders": "olist_orders_dataset.csv",
    "order_items": "olist_order_items_dataset.csv",
    "order_payments": "olist_order_payments_dataset.csv",
    "order_reviews": "olist_order_reviews_dataset.csv",
}

# Prefixos de CEP: ler como texto para não perder o zero à esquerda (01001 ≠ 1001)
COLUNAS_CEP = {
    "geolocation": "geolocation_zip_code_prefix",
    "customers": "customer_zip_code_prefix",
    "sellers": "seller_zip_code_prefix",
}

# Categorias presentes em products, mas ausentes na tabela de tradução
TRADUCOES_FALTANTES = {
    "portateis_cozinha_e_preparadores_de_alimentos": "portable_kitchen_and_food_preparers",
    "pc_gamer": "pc_gamer",
}

# Limites aproximados do território brasileiro.
# A longitude vai até -32 para incluir Fernando de Noronha (≈ -32,4).
LIMITES_BRASIL = {"lat": (-34.0, 5.5), "lng": (-74.0, -32.0)}


def ler_csvs() -> dict[str, pd.DataFrame]:
    """Lê os CSVs aplicando os tipos corretos."""
    dfs = {}
    for tabela, arquivo in ARQUIVOS.items():
        dtype = {COLUNAS_CEP[tabela]: str} if tabela in COLUNAS_CEP else None
        # utf-8-sig: o CSV de tradução vem com BOM no cabeçalho
        dfs[tabela] = pd.read_csv(RAW_DIR / arquivo, dtype=dtype, encoding="utf-8-sig")

    for tabela, coluna in COLUNAS_CEP.items():
        dfs[tabela][coluna] = dfs[tabela][coluna].str.zfill(5)
    return dfs


def tratar(dfs: dict[str, pd.DataFrame]) -> dict[str, pd.DataFrame]:
    """Aplica os tratamentos decididos no notebook de validação."""
    # geolocation: descarta pontos fora do Brasil (31 coordenadas erradas no CSV)
    # e agrega em 1 linha por prefixo de CEP (média das coordenadas)    geo = dfs["geolocation"]
    geo = dfs["geolocation"]
    dentro = (
        geo["geolocation_lat"].between(*LIMITES_BRASIL["lat"])
        & geo["geolocation_lng"].between(*LIMITES_BRASIL["lng"])
    )
    print(f"geolocation: {(~dentro).sum()} pontos fora do Brasil descartados")

    dfs["geolocation"] = (
        geo[dentro]
        .groupby("geolocation_zip_code_prefix", as_index=False)
        .agg(
            lat=("geolocation_lat", "mean"),
            lng=("geolocation_lng", "mean"),
            n_pontos=("geolocation_lat", "size"),
        )
        .rename(columns={"geolocation_zip_code_prefix": "zip_code_prefix"})
    )

    # category_translation: acrescenta as 2 categorias sem tradução
    faltantes = pd.DataFrame(
        list(TRADUCOES_FALTANTES.items()),
        columns=["product_category_name", "product_category_name_english"],
    )
    dfs["category_translation"] = pd.concat(
        [dfs["category_translation"], faltantes], ignore_index=True
    )
    return dfs


def criar_schema(con: sqlite3.Connection) -> None:
    con.executescript((SQL_DIR / "00_schema.sql").read_text(encoding="utf-8"))


def carregar(con: sqlite3.Connection, dfs: dict[str, pd.DataFrame]) -> None:
    """Insere as tabelas na ordem de ARQUIVOS (pais antes de filhas)."""
    for tabela in ARQUIVOS:
        dfs[tabela].to_sql(tabela, con, if_exists="append", index=False)
        print(f"  {tabela:<22} {len(dfs[tabela]):>9,} linhas")
    con.commit()


def validar(con: sqlite3.Connection, dfs: dict[str, pd.DataFrame]) -> None:
    """Roda sql/01_validacao_carga.sql e confere contagens e FKs."""
    script = (SQL_DIR / "01_validacao_carga.sql").read_text(encoding="utf-8")
    # separa as consultas pelo ";" no fim da linha (comentários podem ter ";")
    for bloco in re.split(r";\s*$", script, flags=re.MULTILINE):
        linhas_sql = [l for l in bloco.splitlines() if l.strip() and not l.strip().startswith("--")]
        if not linhas_sql:
            continue
        titulo = next((l.strip()[3:] for l in bloco.splitlines() if re.match(r"\s*-- \d+\. ", l)), "")
        print(f"\n{titulo}")
        print(pd.read_sql(bloco, con).to_string(index=False))

    # Contagens no banco = contagens esperadas (após os tratamentos)
    banco = {t: con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in ARQUIVOS}
    divergentes = {t: (len(dfs[t]), banco[t]) for t in ARQUIVOS if len(dfs[t]) != banco[t]}

    # Violações de FK registradas pelo próprio SQLite
    violacoes = con.execute("PRAGMA foreign_key_check").fetchall()

    print("\n" + "=" * 50)
    print("Contagens banco = esperado:", "OK" if not divergentes else f"DIVERGÊNCIA {divergentes}")
    print("Violações de chave estrangeira:", len(violacoes))
    print("=" * 50)


def main() -> None:
    print(f"Banco: {DB_PATH}")
    dfs = tratar(ler_csvs())

    with sqlite3.connect(DB_PATH) as con:
        con.execute("PRAGMA foreign_keys = ON")
        criar_schema(con)
        print("Schema criado. Carregando tabelas:")
        carregar(con, dfs)
        validar(con, dfs)


if __name__ == "__main__":
    main()
