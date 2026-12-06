-- =====================================================================
-- 03_features_logistica.sql — Prazos, geografia e calendário
-- ---------------------------------------------------------------------
-- Grão: 1 linha por pedido COM itens (98.666 pedidos).
-- Todas as features existem no momento da compra (order_purchase_timestamp):
-- o cliente vê a data estimada no checkout e o limite de postagem é
-- definido na venda.
-- ⚠️ Depende de funções matemáticas (RADIANS, SIN, COS, ASIN, SQRT).
--    O SQLite do ambiente não as tem: são registradas pelo Python
--    (con.create_function) antes de rodar este arquivo e de consultar a view.
-- Decisões (ver notebooks/02_features_sql.ipynb):
--   * Prazo prometido em dias inteiros (DATE), coerente com o alvo.
--   * Prazo de envio = limite de postagem mais tardio do pedido;
--     > 60 dias vira NULL (10 pedidos, 3 com limite em 2020 = erro de cadastro).
--   * Estado do vendedor = vendedor principal (maior valor no pedido).
--   * Distância = Haversine (raio 6.371 km) entre cliente e vendedor;
--     em pedidos com vários vendedores, a MAIOR distância.
--     CEP sem coordenada → NULL.
--   * Black Friday: semana de segunda a Cyber Monday (2016 e 2017);
--     pré-Natal: 1º a 24 de dezembro.
-- Idempotente: apaga e recria a view.
-- =====================================================================

DROP VIEW IF EXISTS vw_features_logistica;

CREATE VIEW vw_features_logistica AS
WITH envio AS (                         -- limite de postagem do pedido
    SELECT order_id, MAX(shipping_limit_date) AS limite_envio
    FROM order_items
    GROUP BY order_id
),
vendedor_pedido AS (                    -- grão item → (pedido, vendedor)
    SELECT order_id, seller_id, SUM(price) AS valor
    FROM order_items
    GROUP BY order_id, seller_id
),
ranking_vendedor AS (                   -- vendedor principal = maior valor
    SELECT order_id, seller_id,
           ROW_NUMBER() OVER (PARTITION BY order_id
                              ORDER BY valor DESC, seller_id) AS posicao
    FROM vendedor_pedido
),
coordenadas AS (                        -- coordenadas em radianos
    SELECT
        vp.order_id,
        RADIANS(gc.lat) AS lat_c, RADIANS(gc.lng) AS lng_c,
        RADIANS(gs.lat) AS lat_v, RADIANS(gs.lng) AS lng_v
    FROM vendedor_pedido AS vp
    JOIN orders    AS o ON o.order_id    = vp.order_id
    JOIN customers AS c ON c.customer_id = o.customer_id
    JOIN sellers   AS s ON s.seller_id   = vp.seller_id
    LEFT JOIN geolocation AS gc ON gc.zip_code_prefix = c.customer_zip_code_prefix
    LEFT JOIN geolocation AS gs ON gs.zip_code_prefix = s.seller_zip_code_prefix
),
distancia AS (                          -- Haversine; a maior do pedido
    SELECT
        order_id,
        MAX(2 * 6371 * ASIN(SQRT(
              SIN((lat_v - lat_c) / 2) * SIN((lat_v - lat_c) / 2)
            + COS(lat_c) * COS(lat_v)
            * SIN((lng_v - lng_c) / 2) * SIN((lng_v - lng_c) / 2)
        ))) AS distancia_km
    FROM coordenadas
    GROUP BY order_id
),
prazos AS (
    SELECT
        o.order_id,
        JULIANDAY(DATE(o.order_estimated_delivery_date))
          - JULIANDAY(DATE(o.order_purchase_timestamp))       AS prazo_prometido_dias,
        ROUND(JULIANDAY(e.limite_envio)
          - JULIANDAY(o.order_purchase_timestamp), 2)         AS prazo_envio_dias
    FROM orders AS o
    JOIN envio  AS e ON e.order_id = o.order_id
)
SELECT
    o.order_id,
    -- prazos
    p.prazo_prometido_dias,
    CASE WHEN p.prazo_envio_dias <= 60 THEN p.prazo_envio_dias END
                                                  AS prazo_envio_dias,
    -- geografia
    c.customer_state                              AS estado_cliente,
    s.seller_state                                AS estado_vendedor,
    (c.customer_state = s.seller_state)           AS mesmo_estado,
    ROUND(d.distancia_km, 1)                      AS distancia_km,
    -- calendário
    CAST(STRFTIME('%w', o.order_purchase_timestamp) AS INTEGER) AS dia_semana,
    CAST(STRFTIME('%m', o.order_purchase_timestamp) AS INTEGER) AS mes,
    CAST(STRFTIME('%H', o.order_purchase_timestamp) AS INTEGER) AS hora,
    (STRFTIME('%w', o.order_purchase_timestamp) IN ('0', '6'))  AS fim_de_semana,
    (DATE(o.order_purchase_timestamp) BETWEEN '2016-11-21' AND '2016-11-28'
     OR DATE(o.order_purchase_timestamp) BETWEEN '2017-11-20' AND '2017-11-27')
                                                  AS semana_black_friday,
    (STRFTIME('%m-%d', o.order_purchase_timestamp) BETWEEN '12-01' AND '12-24')
                                                  AS periodo_natal
FROM orders AS o
JOIN prazos           AS p  ON p.order_id  = o.order_id
JOIN customers        AS c  ON c.customer_id = o.customer_id
JOIN ranking_vendedor AS rv ON rv.order_id = o.order_id AND rv.posicao = 1
JOIN sellers          AS s  ON s.seller_id = rv.seller_id
LEFT JOIN distancia   AS d  ON d.order_id  = o.order_id;