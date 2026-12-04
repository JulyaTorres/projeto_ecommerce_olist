-- =====================================================================
-- 01_validacao_carga.sql — Checagens da carga do banco olist.db
-- Executado ao final de src/data_loader.py (cada consulta é impressa).
-- Resultados esperados nos comentários (carga de 2026-12-03).
-- =====================================================================


-- 1. Linhas por tabela
--    Esperado: igual aos CSVs; geolocation = 19.015 (agregada por CEP),
--    category_translation = 71 + 2 traduções adicionadas = 73.
SELECT 'orders'               AS tabela, COUNT(*) AS linhas FROM orders
UNION ALL SELECT 'order_items',          COUNT(*) FROM order_items
UNION ALL SELECT 'order_payments',       COUNT(*) FROM order_payments
UNION ALL SELECT 'order_reviews',        COUNT(*) FROM order_reviews
UNION ALL SELECT 'customers',            COUNT(*) FROM customers
UNION ALL SELECT 'sellers',              COUNT(*) FROM sellers
UNION ALL SELECT 'products',             COUNT(*) FROM products
UNION ALL SELECT 'geolocation',          COUNT(*) FROM geolocation
UNION ALL SELECT 'category_translation', COUNT(*) FROM category_translation;


-- 2. Integridade referencial com LEFT JOIN (esperado: 0 em todas)
SELECT 'orders sem customer' AS checagem, COUNT(*) AS qtd
FROM orders o LEFT JOIN customers c ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL
UNION ALL
SELECT 'order_items sem pedido', COUNT(*)
FROM order_items oi LEFT JOIN orders o ON o.order_id = oi.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'order_items sem produto', COUNT(*)
FROM order_items oi LEFT JOIN products p ON p.product_id = oi.product_id
WHERE p.product_id IS NULL
UNION ALL
SELECT 'order_items sem vendedor', COUNT(*)
FROM order_items oi LEFT JOIN sellers s ON s.seller_id = oi.seller_id
WHERE s.seller_id IS NULL
UNION ALL
SELECT 'order_payments sem pedido', COUNT(*)
FROM order_payments op LEFT JOIN orders o ON o.order_id = op.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'order_reviews sem pedido', COUNT(*)
FROM order_reviews r LEFT JOIN orders o ON o.order_id = r.order_id
WHERE o.order_id IS NULL
UNION ALL
SELECT 'produtos com categoria sem traducao', COUNT(*)
FROM products p LEFT JOIN category_translation t
       ON t.product_category_name = p.product_category_name
WHERE p.product_category_name IS NOT NULL AND t.product_category_name IS NULL;


-- 3. CEPs sem coordenada (informativo — por isso não há FK para geolocation)
--    Esperado: 278 clientes e 7 vendedores.
SELECT 'clientes sem geolocalizacao' AS checagem, COUNT(*) AS qtd
FROM customers c LEFT JOIN geolocation g ON g.zip_code_prefix = c.customer_zip_code_prefix
WHERE g.zip_code_prefix IS NULL
UNION ALL
SELECT 'vendedores sem geolocalizacao', COUNT(*)
FROM sellers s LEFT JOIN geolocation g ON g.zip_code_prefix = s.seller_zip_code_prefix
WHERE g.zip_code_prefix IS NULL;


-- 4. Pedidos por status e quantos estão sem data de entrega
--    Define o escopo do alvo: só 'delivered' com data de entrega preenchida.
SELECT order_status,
       COUNT(*)                                   AS pedidos,
       SUM(order_delivered_customer_date IS NULL) AS sem_data_entrega
FROM orders
GROUP BY order_status
ORDER BY pedidos DESC;


-- 5. Reviews: mesma avaliação ligada a vários pedidos e pedidos com várias avaliações
SELECT 'review_id ligado a mais de 1 pedido' AS checagem, COUNT(*) AS qtd
FROM (SELECT review_id FROM order_reviews GROUP BY review_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'pedidos com mais de 1 review', COUNT(*)
FROM (SELECT order_id FROM order_reviews GROUP BY order_id HAVING COUNT(*) > 1)
UNION ALL
SELECT 'pedidos sem review', COUNT(*)
FROM orders o LEFT JOIN order_reviews r ON r.order_id = o.order_id
WHERE r.order_id IS NULL;


-- 6. Período coberto pelas compras
SELECT MIN(order_purchase_timestamp) AS primeira_compra,
       MAX(order_purchase_timestamp) AS ultima_compra
FROM orders;
