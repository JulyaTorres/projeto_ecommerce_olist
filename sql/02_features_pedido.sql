-- =====================================================================
-- 02_features_pedido.sql — Features do pedido (itens, categoria, pagamento)
-- ---------------------------------------------------------------------
-- Grão: 1 linha por pedido COM itens (98.666 pedidos; os 775 sem itens
--       são todos não entregues e ficam fora do escopo).
-- Todas as features existem no momento da compra (order_purchase_timestamp).
-- Decisões (ver notebooks/02_features_sql.ipynb):
--   * Peso 0 é erro de cadastro → tratado como NULL (NULLIF).
--   * Nulos de peso/volume mantidos; imputação no Pipeline (Nível 5).
--   * Categoria principal = maior valor (R$) no pedido; empate → alfabética.
--   * Pagamento principal = maior valor pago; parcelas = máximo do pedido,
--     com mínimo 1 (2 pagamentos de cartão registrados com 0 parcelas).
--   * 1 pedido sem pagamento registrado → pagamento_principal 'not_defined'.
-- Idempotente: apaga e recria a view.
-- =====================================================================

DROP VIEW IF EXISTS vw_features_pedido;

CREATE VIEW vw_features_pedido AS
WITH itens AS (                      -- grão item → pedido
    SELECT
        i.order_id,
        COUNT(*)                      AS n_itens,
        COUNT(DISTINCT i.seller_id)   AS n_vendedores,
        COUNT(DISTINCT i.product_id)  AS n_produtos,
        SUM(i.price)                  AS valor_produtos,
        SUM(i.freight_value)          AS valor_frete,
        SUM(NULLIF(p.product_weight_g, 0)) AS peso_total_g,
        SUM(p.product_length_cm * p.product_height_cm * p.product_width_cm)
                                      AS volume_total_cm3
    FROM order_items AS i
    LEFT JOIN products AS p
           ON p.product_id = i.product_id
    GROUP BY i.order_id
),
valor_categoria AS (                 -- valor de cada categoria no pedido
    SELECT
        i.order_id,
        COALESCE(t.product_category_name_english, 'unknown') AS categoria,
        SUM(i.price) AS valor
    FROM order_items AS i
    LEFT JOIN products AS p
           ON p.product_id = i.product_id
    LEFT JOIN category_translation AS t
           ON t.product_category_name = p.product_category_name
    GROUP BY i.order_id, categoria
),
ranking_categoria AS (
    SELECT
        order_id,
        categoria,
        ROW_NUMBER() OVER (PARTITION BY order_id
                           ORDER BY valor DESC, categoria) AS posicao,
        COUNT(*)     OVER (PARTITION BY order_id)          AS n_categorias
    FROM valor_categoria
),
categoria AS (                       -- top 1 por pedido
    SELECT order_id, categoria AS categoria_principal, n_categorias
    FROM ranking_categoria
    WHERE posicao = 1
),
ranking_pagamento AS (
    SELECT
        order_id,
        payment_type,
        payment_installments,
        ROW_NUMBER() OVER (PARTITION BY order_id
                           ORDER BY payment_value DESC, payment_sequential) AS posicao
    FROM order_payments
),
pagamento AS (                       -- grão pagamento → pedido
    SELECT
        order_id,
        MAX(CASE WHEN posicao = 1 THEN payment_type END) AS pagamento_principal,
        COUNT(*)                                         AS n_pagamentos,
        MAX(MAX(payment_installments), 1)                AS n_parcelas,
        MAX(payment_type = 'voucher')                    AS usou_voucher
    FROM ranking_pagamento
    GROUP BY order_id
)
SELECT
    o.order_id,
    it.n_itens,
    it.n_vendedores,
    it.n_produtos,
    c.n_categorias,
    it.valor_produtos,
    it.valor_frete,
    ROUND(it.valor_frete / it.valor_produtos, 4)       AS frete_sobre_valor,
    it.peso_total_g,
    it.volume_total_cm3,
    c.categoria_principal,
    COALESCE(pg.pagamento_principal, 'not_defined')    AS pagamento_principal,
    COALESCE(pg.n_pagamentos, 0)                       AS n_pagamentos,
    COALESCE(pg.n_parcelas, 1)                         AS n_parcelas,
    COALESCE(pg.usou_voucher, 0)                       AS usou_voucher
FROM orders AS o
JOIN      itens     AS it ON it.order_id = o.order_id   -- só pedidos com itens
LEFT JOIN categoria AS c  ON c.order_id  = o.order_id
LEFT JOIN pagamento AS pg ON pg.order_id = o.order_id;