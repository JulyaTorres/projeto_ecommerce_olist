# 🛒 Previsão de atraso na entrega — E-commerce Olist

> 🚧 **Projeto em construção.** Este README acompanha o andamento do projeto e é atualizado a cada etapa.

Pipeline de ciência de dados de ponta a ponta sobre o [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce): os CSVs brutos viram um **banco de dados relacional (SQLite)**, a engenharia de features é feita em **SQL puro** (JOINs, agregações e window functions) e a modelagem fica em **Python**.

---

## 📌 Resumo executivo

_A ser escrito ao final do projeto (Nível 6): problema, abordagem, principal resultado e recomendação em até 5 linhas._

---

## ❓ Problema

### Contexto

Num marketplace, o atraso na entrega é um dos principais motivos de insatisfação do cliente. Quando o pedido já atrasou, resta pouco a fazer. Se o risco for identificado **no momento da compra**, ainda dá para agir.

### Pergunta de negócio

> **No momento da compra, quais pedidos têm maior risco de chegar depois da data de entrega prometida ao cliente?**

### Quem usa o resultado

O **time de operações/logística**, para priorizar o acompanhamento dos pedidos de maior risco, por exemplo:

- avisar o cliente com antecedência;
- priorizar o pedido junto ao vendedor e à transportadora;
- revisar o prazo prometido em rotas ou categorias que atrasam com frequência.

### Definições

| Item | Definição |
| --- | --- |
| **Momento da previsão** | `order_purchase_timestamp` (data e hora da compra). Só entram como features informações conhecidas até esse instante. |
| **Escopo** | Pedidos com `order_status = 'delivered'` e data de entrega ao cliente preenchida. |
| **Variável-alvo** | `atraso = 1` se `DATE(order_delivered_customer_date) > DATE(order_estimated_delivery_date)`; caso contrário, `0`. |
| **Métrica principal** | **PR-AUC**, adequada para classes desbalanceadas. |
| **Métrica de negócio** | **Recall no top 10% de risco**: se o time só consegue acompanhar 10% dos pedidos, que fração dos atrasos ele captura? |

**Por que comparar só as datas no alvo?** A data estimada vem sempre com horário `00:00:00`, enquanto a data de entrega traz a hora real. Comparar os timestamps completos marcaria como atrasado um pedido entregue no próprio dia prometido.

**Cuidado com vazamento de dados (data leakage).** Datas de aprovação, envio e entrega, e a nota da avaliação (escrita depois da entrega), servem para construir o alvo e para a análise exploratória. Nunca entram como features do modelo.

### Análise complementar

A **recompra** é rara no Olist: só **2,08%** dos clientes (1.939 pessoas, por `customer_unique_id`) voltam a comprar em outro dia, contra **6.531 pedidos atrasados**. Por isso ela entra como **segmentação de clientes (RFM + K-means)**, e não como modelo preditivo. A decisão foi confirmada com os dados na análise exploratória (Nível 3).

---

## 🗂️ Dados

- **Fonte:** [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle)
- **Licença:** [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). Dados disponibilizados pela Olist, uso não comercial.
- **Período:** pedidos de set/2016 a out/2018 (~100 mil pedidos)
- **Estrutura:** 9 tabelas relacionais (pedidos, itens, pagamentos, avaliações, clientes, vendedores, produtos, geolocalização e tradução de categorias)

Os CSVs originais **não são versionados**. Para reproduzir, baixe o dataset no Kaggle e coloque os arquivos em `data/raw/`.

### Modelo entidade-relacionamento

```mermaid
erDiagram
    CUSTOMERS ||--o{ ORDERS : "faz"
    ORDERS ||--|{ ORDER_ITEMS : "contém"
    ORDERS ||--o{ ORDER_PAYMENTS : "pago com"
    ORDERS ||--o{ ORDER_REVIEWS : "avaliado em"
    PRODUCTS ||--o{ ORDER_ITEMS : "vendido em"
    SELLERS ||--o{ ORDER_ITEMS : "vende"
    CATEGORY_TRANSLATION |o--o{ PRODUCTS : "traduz"
    GEOLOCATION |o..o{ CUSTOMERS : "CEP (sem FK)"
    GEOLOCATION |o..o{ SELLERS : "CEP (sem FK)"
```

### Banco de dados e qualidade dos dados

Os CSVs são carregados em um banco **SQLite** (`data/olist.db`) com chaves primárias, chaves estrangeiras e índices definidos em [`sql/00_schema.sql`](sql/00_schema.sql). A investigação que embasou o schema está em [`notebooks/01_validacao_dados.ipynb`](notebooks/01_validacao_dados.ipynb), e as checagens da carga estão em [`sql/01_validacao_carga.sql`](sql/01_validacao_carga.sql).

| Tabela | Linhas no banco | Chave primária |
| --- | ---: | --- |
| `orders` | 99.441 | `order_id` |
| `order_items` | 112.650 | `order_id` + `order_item_id` |
| `order_payments` | 103.886 | `order_id` + `payment_sequential` |
| `order_reviews` | 99.224 | `review_id` + `order_id` |
| `customers` | 99.441 | `customer_id` |
| `sellers` | 3.095 | `seller_id` |
| `products` | 32.951 | `product_id` |
| `geolocation` (agregada) | 19.011 | `zip_code_prefix` |
| `category_translation` | 73 | `product_category_name` |

**Principais achados e decisões:**

- **`customer_id` identifica o cliente por pedido**, não a pessoa. `orders` e `customers` têm o mesmo número de linhas. Análises de recompra usam `customer_unique_id`.
- **`geolocation` tem ~1 milhão de pontos para 19.015 prefixos de CEP.** Ela foi agregada para 1 linha por prefixo (média de latitude e longitude), o que evita que os JOINs multipliquem linhas.
- **31 coordenadas fora do Brasil** (no Atlântico, na Europa e até nas Filipinas) distorciam a média de 20 prefixos. Elas são descartadas antes da agregação, o que deixa 19.011 prefixos. O problema só apareceu no Nível 2, quando a distância cliente–vendedor chegou a 8.678 km (depois da correção, o máximo é 3.580 km).
- **CEPs são texto com 5 dígitos.** Lidos como número, perderiam o zero à esquerda (`01001` → `1001`) e quebrariam os JOINs.
- **`review_id` não é único:** 789 avaliações aparecem ligadas a mais de um pedido, com conteúdo idêntico. Por isso a chave primária é o par `review_id` + `order_id`. Além disso, 547 pedidos têm mais de uma avaliação e 768 não têm nenhuma.
- **Integridade referencial:** nenhum registro órfão entre as tabelas transacionais. Duas categorias de produto sem tradução (`pc_gamer` e `portateis_cozinha_e_preparadores_de_alimentos`) foram traduzidas na carga.
- **CEPs sem coordenada:** 279 clientes (~0,3%) e 7 vendedores. Por isso não há chave estrangeira para `geolocation`, e os JOINs com ela usam `LEFT JOIN`.
- **Pedidos não entregues:** 96.478 pedidos estão como `delivered`, e 8 deles não têm data de entrega. Os demais status (enviado, cancelado, indisponível etc.) não têm data de entrega e ficam fora do escopo do alvo.

---

## 🧮 Engenharia de features em SQL

Cada arquivo de `sql/` cria uma **VIEW**. O [`src/features.py`](src/features.py) executa os arquivos em ordem e **materializa** a base final na tabela `tb_modelagem`: **96.470 pedidos entregues, 1 linha por pedido, 32 features e o alvo**. O desenvolvimento e a validação de cada query estão em [`notebooks/02_features_sql.ipynb`](notebooks/02_features_sql.ipynb).

| Arquivo | Features |
| --- | --- |
| [`02_features_pedido.sql`](sql/02_features_pedido.sql) | itens, vendedores e produtos por pedido; valor, frete e frete/valor; peso e volume; categoria principal; forma de pagamento e parcelas |
| [`03_features_logistica.sql`](sql/03_features_logistica.sql) | prazo prometido e prazo de postagem; estados do cliente e do vendedor; distância cliente–vendedor (Haversine); calendário (dia da semana, hora, Black Friday, pré-Natal) |
| [`04_features_historico_vendedor.sql`](sql/04_features_historico_vendedor.sql) | vendas anteriores e ritmo do vendedor; **taxa de atraso histórica**; carga do vendedor e demanda do estado nos 30 dias anteriores |
| [`06_view_modelagem.sql`](sql/06_view_modelagem.sql) | junta tudo, aplica o escopo e cria o alvo (`vw_modelagem`); separa as informações pós-entrega, usadas só na EDA (`vw_pos_entrega`) |

**Regra contra vazamento de dados:** toda feature usa apenas o que era conhecido **antes** do momento da compra. Cada técnica garante isso de um jeito:

- `RANK() - 1` conta as vendas anteriores do vendedor (empates no mesmo segundo não contam).
- Janelas móveis de tempo (`RANGE BETWEEN 30 PRECEDING AND CURRENT ROW EXCLUDE GROUP`) contam só as compras dos 30 dias anteriores.
- A **taxa de atraso histórica** usa uma **linha do tempo de eventos**: compras e desfechos empilhados com `UNION ALL` e somados de forma acumulada por vendedor. Assim, cada compra só "enxerga" os pedidos que já tinham terminado. O atraso passa a contar no dia seguinte à data prometida, e não só na entrega, o que corrige um **viés de censura** (sem isso, a taxa subestimava o atraso, porque os pedidos atrasados ainda estavam a caminho).

<details>
<summary><b>🔍 SQL em destaque: taxa de atraso histórica do vendedor, sem olhar o futuro</b></summary>

```sql
eventos AS (                     -- linha do tempo: compras (tipo 0) + desfechos (tipo 1)
    SELECT order_id, seller_id, compra AS momento, 0 AS tipo,
           0 AS entregue, 0 AS atrasado
    FROM pedido_vendedor
    UNION ALL
    SELECT order_id, seller_id,
           CASE WHEN atrasou THEN DATETIME(DATE(estimada), '+1 day')
                ELSE entrega
           END AS momento,
           1 AS tipo, 1 AS entregue, atrasou AS atrasado
    FROM pedido_vendedor
    WHERE entrega IS NOT NULL
),
acumulado AS (                   -- soma corrida por vendedor ao longo do tempo
    SELECT order_id, seller_id, tipo,
           SUM(entregue) OVER janela AS n_entregas_anteriores,
           SUM(atrasado) OVER janela AS n_atrasos_anteriores
    FROM eventos
    WINDOW janela AS (PARTITION BY seller_id
                      ORDER BY momento, tipo
                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
)
```

A lógica foi conferida contra um cálculo de força bruta em pandas, com 100% de concordância.

</details>

**Outras decisões de qualidade:** peso 0 é tratado como nulo (erro de cadastro); prazo de postagem acima de 60 dias também (há limites cadastrados em 2020, depois do fim do dataset); os nulos são imputados só no pipeline de modelagem, para não usar informação do período de teste.

**Funções matemáticas no SQLite:** o SQLite do ambiente não tem `sin`, `cos` e `asin`. Elas são registradas a partir do Python (`con.create_function`), e a fórmula de Haversine continua escrita em SQL.

---

## 🔎 Principais achados da análise exploratória

Análise em [`notebooks/03_eda.ipynb`](notebooks/03_eda.ipynb), com pedidos de **jan/2017 a ago/2018** (96.203 pedidos, **6,79% atrasados**). O ano de 2016 ficou de fora: são só 267 pedidos, e nov/2016 não existe no dataset.

**1. O atraso derruba a satisfação, e o que importa é a promessa.** A nota média cai de **4,29** (no prazo) para **2,27** (atrasado). A nota antes do prazo quase não muda; depois dele, despenca.

![Atraso vs. nota da avaliação](reports/figures/04_atraso_vs_nota.png)

**2. A taxa de atraso não é estável no tempo.** Ela fica em ~3% na maior parte de 2017 e tem picos de **12,4%** na Black Friday de 2017 e **19,0%** em mar/2018. Os picos parecem sistêmicos (afetam o marketplace como um todo), então a validação do modelo precisa ser temporal e avaliada mês a mês.

![Volume e taxa de atraso por mês](reports/figures/01_volume_taxa_atraso_mensal.png)

**3. O prazo é folgado, e os atrasos são falhas reais.** O prazo prometido tem mediana de **24 dias**, contra **10 dias** de entrega real: 91,9% dos pedidos chegam antes do prazo. Quando o pedido atrasa, porém, a mediana é de **7 dias além do prazo**. Identificar os pedidos seguros permitiria prometer prazos mais curtos sem aumentar o risco.

**4. A geografia importa, mas pelo prazo, e não só pela distância.** O Nordeste lidera o atraso (AL 21,5%, MA 17,5%), enquanto estados do Norte, mesmo distantes, ficam em ~3%, porque recebem prazos muito longos. O RJ, vizinho de SP, tem 12,1% de atraso e concentra cerca de 1 em cada 4 atrasos do dataset.

![Taxa de atraso por estado](reports/figures/03_atraso_por_estado.png)

---

## 🏗️ Arquitetura do pipeline

```
CSVs (Kaggle) ──► data_loader.py ──► olist.db (SQLite) ──► sql/02–06 (views) ──► features.py ──► tb_modelagem ──► modelos (train.py / evaluate.py)
```

**Por que SQLite?** Não exige servidor, suporta window functions e deixa o projeto fácil de reproduzir em qualquer máquina. As features estão em SQL padrão, com poucas funções específicas do SQLite (`JULIANDAY`, `STRFTIME`), o que mantém viável uma migração futura para PostgreSQL.

**Por que materializar?** Recalcular as views a cada leitura leva alguns minutos. O `features.py` calcula tudo uma vez e grava as tabelas `tb_modelagem` e `tb_pos_entrega`, que a EDA e a modelagem leem em segundos.

---

## 🧰 Stack

SQL (SQLite) · Python · pandas · scikit-learn · LightGBM · matplotlib · Jupyter

---

## 📁 Estrutura do repositório

```
projeto_ecommerce_olist/
├── data/raw/          # CSVs originais (não versionados)
├── data/olist.db      # banco SQLite gerado pelo data_loader.py (não versionado)
├── sql/               # schema, validação da carga e features em SQL
├── src/               # config, carga (data_loader.py), features, treino e avaliação
├── notebooks/         # validação, EDA, segmentação RFM e modelagem
├── reports/figures/   # gráficos usados neste README
├── docs/              # diagramas
└── tests/             # testes simples de integridade
```

---

## 🗺️ Andamento

| Nível | Etapa | Status |
| --- | --- | --- |
| 0 | Definição do problema e setup | ✅ |
| 1 | Modelagem e carga do banco de dados | ✅ |
| 2 | Engenharia de features em SQL | ✅ (falta a base RFM, usada no Nível 4) |
| 3 | Análise exploratória e decisão do problema | ✅ |
| 4 | Análise multivariada, segmentação RFM e insights | ⏳ |
| 5 | Modelagem preditiva (validação temporal, LightGBM, SHAP) | ⏳ |
| 6 | Conclusão e publicação | ⏳ |

---

## ▶️ Como rodar

```bash
# 1. Ambiente
conda create -n olist python=3.11 -y
conda activate olist
pip install -r requirements.txt

# 2. Dados: baixe o dataset no Kaggle e coloque os 9 CSVs em data/raw/

# 3. Monta o banco SQLite (data/olist.db) e roda as checagens da carga
python src/data_loader.py

# 4. Cria as views de features e materializa a base de modelagem (tb_modelagem)
python src/features.py
```

Sempre que o passo 3 for executado de novo, rode também o passo 4: as tabelas materializadas não se atualizam sozinhas.

Em um notebook ou script, a base pronta é lida com:

```python
from features import carregar_base   # com a pasta src/ no sys.path
base = carregar_base()                  # tb_modelagem
```

_As próximas etapas (segmentação RFM e modelagem) serão adicionadas conforme o projeto avança._

---

## 👩‍💻 Autora

**Júlya Rocha** · [LinkedIn](https://www.linkedin.com/in/julyarocha) · [GitHub](https://github.com/JulyaTorres)
