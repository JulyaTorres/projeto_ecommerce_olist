"""Engenharia de features em SQL: cria as views e materializa a base final.

Uso (a partir da raiz do projeto, depois de src/data_loader.py):
    python src/features.py

Etapas:
    1. Abre a conexão com o banco já preparada (PRAGMAs de desempenho e
       funções matemáticas que o SQLite do ambiente não tem).
    2. Executa os arquivos sql/02 a sql/06 em ordem (cada um cria uma VIEW).
    3. Materializa as views finais em tabelas (tb_modelagem e
       tb_pos_entrega), para a EDA e a modelagem lerem os dados prontos.
    4. Confere o resultado: 1 linha por pedido do escopo.

Em outro script ou notebook:
    from features import carregar_base
    base = carregar_base()
"""

import math
import sqlite3

import pandas as pd

from config import DB_PATH, SQL_DIR

# Ordem de execução (o 06 depende das views 02–04)
ARQUIVOS_SQL = [
    "02_features_pedido.sql",
    "03_features_logistica.sql",
    "04_features_historico_vendedor.sql",
    "06_view_modelagem.sql",
]

# view → tabela materializada
MATERIALIZAR = {
    "vw_modelagem": "tb_modelagem",
    "vw_pos_entrega": "tb_pos_entrega",
}

N_PEDIDOS_ESCOPO = 96_470  # pedidos delivered com data de entrega

# O SQLite do ambiente foi compilado sem funções matemáticas;
# elas são registradas a partir do Python (usadas na Haversine do 03).
FUNCOES_MATEMATICAS = {
    "radians": math.radians,
    "sin": math.sin,
    "cos": math.cos,
    "asin": math.asin,
    "sqrt": math.sqrt,
}


def _ignora_nulo(func):
    """Devolve NULL quando a entrada é NULL (CEP sem coordenada), em vez de quebrar."""
    return lambda x: None if x is None else func(x)


def conectar() -> sqlite3.Connection:
    """Abre o banco com as configurações que as queries de features exigem."""
    con = sqlite3.connect(DB_PATH)
    con.execute("PRAGMA temp_store = MEMORY")    # ordenações na RAM
    con.execute("PRAGMA cache_size = -262144")   # cache de ~256 MB
    for nome, func in FUNCOES_MATEMATICAS.items():
        con.create_function(nome, 1, _ignora_nulo(func), deterministic=True)
    return con


def criar_views(con: sqlite3.Connection) -> None:
    """Executa os arquivos de features na ordem de ARQUIVOS_SQL."""
    for arquivo in ARQUIVOS_SQL:
        con.executescript((SQL_DIR / arquivo).read_text(encoding="utf-8"))
        print(f"  ✔ {arquivo}")


def materializar(con: sqlite3.Connection) -> None:
    """Grava as views finais como tabelas (calcula uma vez, lê rápido depois)."""
    for view, tabela in MATERIALIZAR.items():
        con.execute(f"DROP TABLE IF EXISTS {tabela}")
        con.execute(f"CREATE TABLE {tabela} AS SELECT * FROM {view}")
        con.execute(f"CREATE UNIQUE INDEX idx_{tabela}_order_id ON {tabela} (order_id)")
        print(f"  ✔ {view} → {tabela}")
    con.commit()


def validar(con: sqlite3.Connection) -> None:
    """Confere que cada tabela tem 1 linha por pedido do escopo."""
    for tabela in MATERIALIZAR.values():
        n, n_distintos = con.execute(
            f"SELECT COUNT(*), COUNT(DISTINCT order_id) FROM {tabela}"
        ).fetchone()
        assert n == n_distintos == N_PEDIDOS_ESCOPO, (
            f"{tabela}: {n} linhas / {n_distintos} pedidos distintos "
            f"(esperado {N_PEDIDOS_ESCOPO})"
        )
        print(f"  ✔ {tabela}: {n:,} pedidos, 1 linha por pedido")

    n_atrasos, taxa = con.execute(
        "SELECT SUM(atraso), AVG(atraso) FROM tb_modelagem"
    ).fetchone()
    print(f"  Pedidos atrasados: {n_atrasos:,} ({taxa:.2%})")


def carregar_base(tabela: str = "tb_modelagem") -> pd.DataFrame:
    """Lê uma tabela materializada (rodar `python src/features.py` antes)."""
    datas = ["data_compra"] if tabela == "tb_modelagem" else None
    con = sqlite3.connect(DB_PATH)
    try:
        return pd.read_sql(f"SELECT * FROM {tabela}", con, parse_dates=datas)
    finally:
        con.close()


def main() -> None:
    print(f"Banco: {DB_PATH}")
    con = conectar()
    try:
        print("Criando views:")
        criar_views(con)
        print("Materializando:")
        materializar(con)
        print("Validando:")
        validar(con)
    finally:
        con.close()


if __name__ == "__main__":
    main()