-- =====================================================================
-- 00_schema.sql — Esquema relacional do dataset Olist (SQLite)
-- ---------------------------------------------------------------------
-- Decisões (ver notebooks/01_validacao_dados.ipynb):
--   * Datas em TEXT no formato ISO 'YYYY-MM-DD HH:MM:SS' (SQLite não tem
--     tipo DATE; o formato ISO permite comparar e usar DATE()/JULIANDAY()).
--   * Prefixos de CEP em TEXT com 5 dígitos (preserva zeros à esquerda).
--   * order_reviews: PK composta (review_id, order_id) — o mesmo review_id
--     aparece ligado a mais de um pedido.
--   * geolocation: carregada AGREGADA (1 linha por prefixo de CEP).
--     Sem FK de customers/sellers para geolocation: há CEPs sem coordenada.
--   * Nomes de colunas mantidos como no CSV original (incluindo o typo
--     "lenght" em products), para rastreabilidade.
--   * FKs só são verificadas no SQLite com PRAGMA foreign_keys = ON,
--     ativado em cada conexão pelo data_loader.py.
-- Idempotente: apaga e recria as tabelas (filhas primeiro).
-- =====================================================================

DROP TABLE IF EXISTS order_reviews;
DROP TABLE IF EXISTS order_payments;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS customers;
DROP TABLE IF EXISTS sellers;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS category_translation;
DROP TABLE IF EXISTS geolocation;

-- ---------------------------------------------------------------------
-- Tabelas de apoio
-- ---------------------------------------------------------------------

CREATE TABLE category_translation (
    product_category_name          TEXT PRIMARY KEY,
    product_category_name_english  TEXT NOT NULL
);

-- 1 linha por prefixo de CEP (média das coordenadas de todos os pontos)
CREATE TABLE geolocation (
    zip_code_prefix  TEXT PRIMARY KEY,
    lat              REAL NOT NULL,
    lng              REAL NOT NULL,
    n_pontos         INTEGER NOT NULL      -- nº de pontos agregados
);

-- ---------------------------------------------------------------------
-- Entidades
-- ---------------------------------------------------------------------

-- 1 linha = 1 cliente POR PEDIDO; a pessoa é customer_unique_id
CREATE TABLE customers (
    customer_id               TEXT PRIMARY KEY,
    customer_unique_id        TEXT NOT NULL,
    customer_zip_code_prefix  TEXT NOT NULL,
    customer_city             TEXT,
    customer_state            TEXT
);

CREATE TABLE sellers (
    seller_id               TEXT PRIMARY KEY,
    seller_zip_code_prefix  TEXT NOT NULL,
    seller_city             TEXT,
    seller_state            TEXT
);

CREATE TABLE products (
    product_id                  TEXT PRIMARY KEY,
    product_category_name       TEXT REFERENCES category_translation (product_category_name),
    product_name_lenght         INTEGER,
    product_description_lenght  INTEGER,
    product_photos_qty          INTEGER,
    product_weight_g            REAL,
    product_length_cm           REAL,
    product_height_cm           REAL,
    product_width_cm            REAL
);

-- ---------------------------------------------------------------------
-- Fatos (transações)
-- ---------------------------------------------------------------------

CREATE TABLE orders (
    order_id                       TEXT PRIMARY KEY,
    customer_id                    TEXT NOT NULL REFERENCES customers (customer_id),
    order_status                   TEXT NOT NULL,
    order_purchase_timestamp       TEXT NOT NULL,
    order_approved_at              TEXT,
    order_delivered_carrier_date   TEXT,
    order_delivered_customer_date  TEXT,
    order_estimated_delivery_date  TEXT NOT NULL
);

-- 1 linha = 1 item de um pedido
CREATE TABLE order_items (
    order_id             TEXT    NOT NULL REFERENCES orders (order_id),
    order_item_id        INTEGER NOT NULL,
    product_id           TEXT    NOT NULL REFERENCES products (product_id),
    seller_id            TEXT    NOT NULL REFERENCES sellers (seller_id),
    shipping_limit_date  TEXT    NOT NULL,
    price                REAL    NOT NULL,
    freight_value        REAL    NOT NULL,
    PRIMARY KEY (order_id, order_item_id)
);

-- 1 linha = 1 pagamento de um pedido (pode haver vários)
CREATE TABLE order_payments (
    order_id              TEXT    NOT NULL REFERENCES orders (order_id),
    payment_sequential    INTEGER NOT NULL,
    payment_type          TEXT    NOT NULL,
    payment_installments  INTEGER NOT NULL,
    payment_value         REAL    NOT NULL,
    PRIMARY KEY (order_id, payment_sequential)
);

-- 1 linha = 1 avaliação ligada a 1 pedido
CREATE TABLE order_reviews (
    review_id                TEXT    NOT NULL,
    order_id                 TEXT    NOT NULL REFERENCES orders (order_id),
    review_score             INTEGER NOT NULL CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title     TEXT,
    review_comment_message   TEXT,
    review_creation_date     TEXT NOT NULL,
    review_answer_timestamp  TEXT NOT NULL,
    PRIMARY KEY (review_id, order_id)
);

-- ---------------------------------------------------------------------
-- Índices nas colunas usadas em JOIN que não são a 1ª coluna de uma PK
-- (a PK já cria índice para sua 1ª coluna)
-- ---------------------------------------------------------------------

CREATE INDEX idx_orders_customer_id         ON orders (customer_id);
CREATE INDEX idx_orders_purchase_timestamp  ON orders (order_purchase_timestamp);
CREATE INDEX idx_order_items_product_id     ON order_items (product_id);
CREATE INDEX idx_order_items_seller_id      ON order_items (seller_id);
CREATE INDEX idx_order_reviews_order_id     ON order_reviews (order_id);
CREATE INDEX idx_customers_unique_id        ON customers (customer_unique_id);
