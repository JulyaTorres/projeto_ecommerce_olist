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

A **recompra** é rara no Olist, então entra como **segmentação de clientes (RFM + K-means)**, por `customer_unique_id`, e não como modelo preditivo. A decisão final do problema principal será validada com os dados na análise exploratória (Nível 3).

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
| `geolocation` (agregada) | 19.015 | `zip_code_prefix` |
| `category_translation` | 73 | `product_category_name` |

**Principais achados e decisões:**

- **`customer_id` identifica o cliente por pedido**, não a pessoa. `orders` e `customers` têm o mesmo número de linhas. Análises de recompra usam `customer_unique_id`.
- **`geolocation` tem ~1 milhão de pontos para 19.015 prefixos de CEP.** Ela foi agregada para 1 linha por prefixo (média de latitude e longitude), o que evita que os JOINs multipliquem linhas.
- **CEPs são texto com 5 dígitos.** Lidos como número, perderiam o zero à esquerda (`01001` → `1001`) e quebrariam os JOINs.
- **`review_id` não é único:** 789 avaliações aparecem ligadas a mais de um pedido, com conteúdo idêntico. Por isso a chave primária é o par `review_id` + `order_id`. Além disso, 547 pedidos têm mais de uma avaliação e 768 não têm nenhuma.
- **Integridade referencial:** nenhum registro órfão entre as tabelas transacionais. Duas categorias de produto sem tradução (`pc_gamer` e `portateis_cozinha_e_preparadores_de_alimentos`) foram traduzidas na carga.
- **CEPs sem coordenada:** 278 clientes (~0,3%) e 7 vendedores. Por isso não há chave estrangeira para `geolocation`, e os JOINs com ela usam `LEFT JOIN`.
- **Pedidos não entregues:** 96.478 pedidos estão como `delivered`, e 8 deles não têm data de entrega. Os demais status (enviado, cancelado, indisponível etc.) não têm data de entrega e ficam fora do escopo do alvo.

---

## 🏗️ Arquitetura do pipeline

```
CSVs (Kaggle) ──► data_loader.py ──► olist.db (SQLite) ──► sql/*.sql (features) ──► features.py ──► modelos (train.py / evaluate.py)
```

**Por que SQLite?** Não exige servidor, suporta window functions e deixa o projeto fácil de reproduzir em qualquer máquina. Como a conexão passa pelo SQLAlchemy, migrar para PostgreSQL no futuro exige pouco mais do que trocar a string de conexão.

---

## 🧰 Stack

SQL (SQLite) · Python · pandas · SQLAlchemy · scikit-learn · LightGBM · matplotlib / seaborn · Jupyter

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
| 2 | Engenharia de features em SQL | ⏳ |
| 3 | Análise exploratória e decisão do problema | ⏳ |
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
```

_As próximas etapas (features, EDA e modelagem) serão adicionadas conforme o projeto avança._

---

## 👩‍💻 Autora

**Júlya Rocha** · [LinkedIn](https://www.linkedin.com/in/julyarocha) · [GitHub](https://github.com/JulyaTorres)
