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

### Modelo entidade-relacionamento (rascunho)

```mermaid
erDiagram
    CUSTOMERS ||--o{ ORDERS : "faz"
    ORDERS ||--|{ ORDER_ITEMS : "contém"
    ORDERS ||--o{ ORDER_PAYMENTS : "pago com"
    ORDERS ||--o{ ORDER_REVIEWS : "avaliado em"
    PRODUCTS ||--o{ ORDER_ITEMS : "vendido em"
    SELLERS ||--o{ ORDER_ITEMS : "vende"
    PRODUCT_CATEGORY_TRANSLATION ||--o{ PRODUCTS : "traduz"
```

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

## 📁 Estrutura do repositório (planejada)

```
projeto_ecommerce_olist/
├── data/raw/          # CSVs originais (não versionados)
├── sql/               # schema, validação da carga e features em SQL
├── src/               # ETL, features, treino e avaliação (.py)
├── notebooks/         # validação, EDA, segmentação RFM e modelagem
├── reports/figures/   # gráficos usados neste README
├── docs/              # diagramas
└── tests/             # testes simples de integridade
```

---

## 🗺️ Andamento

| Nível | Etapa | Status |
| --- | --- | --- |
| 0 | Definição do problema e setup | 🔄 em andamento |
| 1 | Modelagem e carga do banco de dados | ⏳ |
| 2 | Engenharia de features em SQL | ⏳ |
| 3 | Análise exploratória e decisão do problema | ⏳ |
| 4 | Análise multivariada, segmentação RFM e insights | ⏳ |
| 5 | Modelagem preditiva (validação temporal, LightGBM, SHAP) | ⏳ |
| 6 | Conclusão e publicação | ⏳ |

---

## ▶️ Como rodar

_Instruções completas ao final do projeto._

---

## 👩‍💻 Autora

**Júlya Rocha** · [LinkedIn](https://www.linkedin.com/in/julyarocha) · [GitHub](https://github.com/JulyaTorres)
