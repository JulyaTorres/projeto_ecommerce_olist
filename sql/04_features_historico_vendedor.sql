-- =====================================================================
-- 04_features_historico_vendedor.sql — Histórico do vendedor e volume recente
-- ---------------------------------------------------------------------
-- Grão: 1 linha por pedido COM itens (98.666), usando o VENDEDOR PRINCIPAL
--       (maior valor no pedido). Os cálculos são feitos no grão
--       (pedido, vendedor), para que pedidos com vários vendedores contem
--       no histórico de todos eles.
-- Regra contra vazamento: toda feature usa só eventos ESTRITAMENTE
-- anteriores ao order_purchase_timestamp do pedido:
--   * RANK() - 1                  → vendas anteriores (empates não contam)
--   * ORDER BY momento, tipo      → compra vem antes de desfecho no mesmo segundo
--   * RANGE ... EXCLUDE GROUP     → janela de 30 dias sem a própria compra/empates
-- Decisões (ver notebooks/02_features_sql.ipynb):
--   * Taxa de atraso = atrasos / desfechos conhecidos antes da compra.
--     Viés de censura corrigido: o atraso fica conhecido no dia seguinte à
--     data prometida (não só na entrega). Sem desfechos → NULL (não 0).
--   * Volume recente: compras nos 30 dias anteriores, do vendedor e do
--     estado do cliente.
-- Idempotente: apaga e recria a view.
-- =====================================================================

DROP VIEW IF EXISTS vw_features_historico_vendedor;

CREATE VIEW vw_features_historico_vendedor AS
WITH pedido_vendedor AS MATERIALIZED (  -- base reaproveitada: calculada 1 vez
    SELECT
        i.order_id,
        i.seller_id,
        o.order_purchase_timestamp            AS compra,
        JULIANDAY(o.order_purchase_timestamp) AS dia_compra,
        o.order_delivered_customer_date       AS entrega,
        o.order_estimated_delivery_date       AS estimada,
        (DATE(o.order_delivered_customer_date)
           > DATE(o.order_estimated_delivery_date)) AS atrasou,
        SUM(i.price)                          AS valor
    FROM order_items AS i
    JOIN orders AS o ON o.order_id = i.order_id
    GROUP BY i.order_id, i.seller_id
),
experiencia AS (                        -- vendas anteriores e ritmo
    SELECT
        order_id,
        seller_id,
        RANK() OVER (PARTITION BY seller_id ORDER BY compra) - 1
            AS n_pedidos_anteriores_vendedor,
        ROUND(JULIANDAY(compra)
              - JULIANDAY(LAG(compra) OVER (PARTITION BY seller_id ORDER BY compra)), 2)
            AS dias_desde_pedido_anterior,
        COUNT(*) OVER (PARTITION BY seller_id
                       ORDER BY dia_compra
                       RANGE BETWEEN 30 PRECEDING AND CURRENT ROW
                       EXCLUDE GROUP)
            AS pedidos_vendedor_30d
    FROM pedido_vendedor
),
eventos AS (                            -- linha do tempo: compras + desfechos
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
acumulado AS (
    SELECT
        order_id,
        seller_id,
        tipo,
        SUM(entregue) OVER janela AS n_entregas_anteriores,
        SUM(atrasado) OVER janela AS n_atrasos_anteriores
    FROM eventos
    WINDOW janela AS (PARTITION BY seller_id
                      ORDER BY momento, tipo
                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
),
historico AS (
    SELECT
        order_id,
        seller_id,
        n_entregas_anteriores,
        ROUND(1.0 * n_atrasos_anteriores / NULLIF(n_entregas_anteriores, 0), 4)
            AS taxa_atraso_vendedor
    FROM acumulado
    WHERE tipo = 0
),
vendedor_principal AS (
    SELECT order_id, seller_id
    FROM (
        SELECT order_id, seller_id,
               ROW_NUMBER() OVER (PARTITION BY order_id
                                  ORDER BY valor DESC, seller_id) AS posicao
        FROM pedido_vendedor
    )
    WHERE posicao = 1
),
demanda_estado AS (                     -- compras no estado do cliente, 30 dias
    SELECT
        o.order_id,
        COUNT(*) OVER (PARTITION BY c.customer_state
                       ORDER BY JULIANDAY(o.order_purchase_timestamp)
                       RANGE BETWEEN 30 PRECEDING AND CURRENT ROW
                       EXCLUDE GROUP) AS pedidos_estado_30d
    FROM orders AS o
    JOIN customers AS c ON c.customer_id = o.customer_id
)
SELECT
    vp.order_id,
    e.n_pedidos_anteriores_vendedor,
    e.dias_desde_pedido_anterior,
    h.n_entregas_anteriores,
    h.taxa_atraso_vendedor,
    e.pedidos_vendedor_30d,
    d.pedidos_estado_30d
FROM vendedor_principal AS vp
JOIN experiencia    AS e ON e.order_id = vp.order_id AND e.seller_id = vp.seller_id
JOIN historico      AS h ON h.order_id = vp.order_id AND h.seller_id = vp.seller_id
JOIN demanda_estado AS d ON d.order_id = vp.order_id;