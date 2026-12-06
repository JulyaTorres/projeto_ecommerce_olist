-- =====================================================================
-- 06_view_modelagem.sql — Base final de modelagem + base pós-entrega (EDA)
-- ---------------------------------------------------------------------
-- vw_modelagem: 1 linha por pedido do ESCOPO (96.470), com todas as
--   features dos arquivos 02–04 e o alvo.
--   Escopo: order_status = 'delivered' e data de entrega preenchida.
--   Alvo:   atraso = 1 se DATE(entrega) > DATE(data estimada).
--   data_compra fica na base para o split temporal (não é feature).
-- vw_pos_entrega: informações que só existem DEPOIS da compra
--   (tempo real de entrega, dias de atraso, nota da avaliação).
--   ⚠️ Uso exclusivo na EDA — NUNCA como feature (data leakage).
--   1 review por pedido: a mais recente (547 pedidos têm mais de uma).
-- Dependência: as views 02, 03 e 04 precisam existir; a 03 exige as
--   funções matemáticas registradas pelo Python.
-- Idempotente: apaga e recria as views.
-- =====================================================================

DROP VIEW IF EXISTS vw_modelagem;

CREATE VIEW vw_modelagem AS
SELECT
    o.order_id,
    o.order_purchase_timestamp                           AS data_compra,
    -- pedido (02)
    p.n_itens, p.n_vendedores, p.n_produtos, p.n_categorias,
    p.valor_produtos, p.valor_frete, p.frete_sobre_valor,
    p.peso_total_g, p.volume_total_cm3,
    p.categoria_principal, p.pagamento_principal,
    p.n_pagamentos, p.n_parcelas, p.usou_voucher,
    -- logística (03)
    l.prazo_prometido_dias, l.prazo_envio_dias,
    l.estado_cliente, l.estado_vendedor, l.mesmo_estado, l.distancia_km,
    l.dia_semana, l.mes, l.hora, l.fim_de_semana,
    l.semana_black_friday, l.periodo_natal,
    -- histórico do vendedor (04)
    h.n_pedidos_anteriores_vendedor, h.dias_desde_pedido_anterior,
    h.n_entregas_anteriores, h.taxa_atraso_vendedor,
    h.pedidos_vendedor_30d, h.pedidos_estado_30d,
    -- alvo
    (DATE(o.order_delivered_customer_date)
       > DATE(o.order_estimated_delivery_date))          AS atraso
FROM orders AS o
JOIN vw_features_pedido             AS p ON p.order_id = o.order_id
JOIN vw_features_logistica          AS l ON l.order_id = o.order_id
JOIN vw_features_historico_vendedor AS h ON h.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL;


DROP VIEW IF EXISTS vw_pos_entrega;

CREATE VIEW vw_pos_entrega AS
WITH review_mais_recente AS (
    SELECT order_id, review_score, review_comment_message
    FROM (
        SELECT order_id, review_score, review_comment_message,
               ROW_NUMBER() OVER (PARTITION BY order_id
                                  ORDER BY review_answer_timestamp DESC,
                                           review_id) AS posicao
        FROM order_reviews
    )
    WHERE posicao = 1
)
SELECT
    o.order_id,
    JULIANDAY(DATE(o.order_delivered_customer_date))
      - JULIANDAY(DATE(o.order_purchase_timestamp))       AS dias_entrega_real,
    JULIANDAY(DATE(o.order_delivered_customer_date))
      - JULIANDAY(DATE(o.order_estimated_delivery_date))  AS dias_vs_prometido,
    r.review_score                                        AS nota_review,
    (r.review_comment_message IS NOT NULL)                AS tem_comentario
FROM orders AS o
LEFT JOIN review_mais_recente AS r ON r.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL;