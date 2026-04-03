--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- Практическая работа — Модуль 12
-- =========================================

-- =========================================
-- Часть 1. UNION и UNION ALL
-- =========================================

-- 1.1. UNION ALL — единый журнал событий: добыча + простои
SELECT
    'Добыча'::text AS event_type,
    fp.date_id,
    fp.equipment_id,
    e.equipment_name,
    fp.tons_mined::numeric AS metric_value,
    'тонн'::text AS unit
FROM fact_production fp
JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
WHERE fp.date_id = 20240315

UNION ALL

SELECT
    'Простой'::text AS event_type,
    fd.date_id,
    fd.equipment_id,
    e.equipment_name,
    fd.duration_min::numeric AS metric_value,
    'мин.'::text AS unit
FROM fact_equipment_downtime fd
JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
WHERE fd.date_id = 20240315

ORDER BY equipment_name, event_type;


-- 1.2. UNION — шахты, упоминаемые в добыче или простоях за Q1 2024
SELECT m.mine_name, 'Добыча'::text AS source
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
WHERE fp.date_id BETWEEN 20240101 AND 20240331

UNION

SELECT m.mine_name, 'Простой'::text AS source
FROM fact_equipment_downtime fd
JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
JOIN dim_mine m ON e.mine_id = m.mine_id
WHERE fd.date_id BETWEEN 20240101 AND 20240331

ORDER BY mine_name, source;


-- 1.3. UNION ALL с агрегацией — сводный отчёт по шахтам
SELECT mine_name, metric, value
FROM (
    SELECT
        m.mine_name,
        'Добыча (тонн)'::text AS metric,
        ROUND(SUM(fp.tons_mined)::numeric, 0) AS value
    FROM fact_production fp
    JOIN dim_mine m ON fp.mine_id = m.mine_id
    WHERE fp.date_id BETWEEN 20240301 AND 20240331
    GROUP BY m.mine_name

    UNION ALL

    SELECT
        m.mine_name,
        'Простои (часы)'::text AS metric,
        ROUND((SUM(fd.duration_min) / 60.0)::numeric, 0) AS value
    FROM fact_equipment_downtime fd
    JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
    JOIN dim_mine m ON e.mine_id = m.mine_id
    WHERE fd.date_id BETWEEN 20240301 AND 20240331
    GROUP BY m.mine_name

    UNION ALL

    SELECT
        m.mine_name,
        'Качество Fe (%)'::text AS metric,
        ROUND(AVG(q.fe_content)::numeric, 2) AS value
    FROM fact_ore_quality q
    JOIN dim_mine m ON q.mine_id = m.mine_id
    WHERE q.date_id BETWEEN 20240301 AND 20240331
    GROUP BY m.mine_name
) combined
ORDER BY mine_name, metric;


-- =========================================
-- Часть 2. EXCEPT
-- =========================================

-- 2.1. Оборудование, участвовавшее в добыче, но без простоев в марте
SELECT equipment_id
FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240331

EXCEPT

SELECT equipment_id
FROM fact_equipment_downtime
WHERE date_id BETWEEN 20240301 AND 20240331

ORDER BY equipment_id;


-- 2.2. EXCEPT с расшифровкой
SELECT
    e.equipment_name,
    et.type_name,
    m.mine_name
FROM dim_equipment e
JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
JOIN dim_mine m ON e.mine_id = m.mine_id
WHERE e.equipment_id IN (
    SELECT equipment_id
    FROM fact_production
    WHERE date_id BETWEEN 20240301 AND 20240331

    EXCEPT

    SELECT equipment_id
    FROM fact_equipment_downtime
    WHERE date_id BETWEEN 20240301 AND 20240331
)
ORDER BY e.equipment_name;


-- =========================================
-- Часть 3. INTERSECT
-- =========================================

-- 3.1. Оборудование, у которого есть и добыча, и простои в марте
SELECT equipment_id
FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240331

INTERSECT

SELECT equipment_id
FROM fact_equipment_downtime
WHERE date_id BETWEEN 20240301 AND 20240331

ORDER BY equipment_id;


-- 3.2. Операторы, упомянутые и в добыче, и в простоях
SELECT operator_id
FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240331

INTERSECT

SELECT operator_id
FROM fact_equipment_downtime
WHERE date_id BETWEEN 20240301 AND 20240331
  AND operator_id IS NOT NULL

ORDER BY operator_id;


-- =========================================
-- Часть 4. LATERAL JOIN
-- =========================================

-- 4.1. Для каждой активной шахты — 3 рекордные смены по добыче
SELECT
    m.mine_name,
    top3.full_date,
    top3.equipment_name,
    top3.tons_mined
FROM dim_mine m
CROSS JOIN LATERAL (
    SELECT
        d.full_date,
        e.equipment_name,
        fp.tons_mined
    FROM fact_production fp
    JOIN dim_date d ON fp.date_id = d.date_id
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    WHERE fp.mine_id = m.mine_id
      AND fp.date_id BETWEEN 20240101 AND 20240331
    ORDER BY fp.tons_mined DESC
    LIMIT 3
) top3
WHERE m.status = 'active'
ORDER BY m.mine_name, top3.tons_mined DESC;


-- 4.2. LEFT JOIN LATERAL — включая шахты без добычи
SELECT
    m.mine_name,
    top3.full_date,
    top3.equipment_name,
    top3.tons_mined
FROM dim_mine m
LEFT JOIN LATERAL (
    SELECT
        d.full_date,
        e.equipment_name,
        fp.tons_mined
    FROM fact_production fp
    JOIN dim_date d ON fp.date_id = d.date_id
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    WHERE fp.mine_id = m.mine_id
      AND fp.date_id BETWEEN 20240101 AND 20240331
    ORDER BY fp.tons_mined DESC
    LIMIT 3
) top3 ON TRUE
ORDER BY m.mine_name, top3.tons_mined DESC NULLS LAST;


-- 4.3. LATERAL с табличной функцией
SELECT
    m.mine_name,
    r.shift_name,
    r.operator_name,
    r.total_tons
FROM dim_mine m
CROSS JOIN LATERAL fn_mine_production_report(
    m.mine_id, 20240101, 20240131
) r
WHERE m.status = 'active'
ORDER BY m.mine_name, r.total_tons DESC;


-- =========================================
-- Часть 5. Комбинирование операторов набора
-- =========================================

WITH lhd_operators AS (
    SELECT DISTINCT fp.operator_id
    FROM fact_production fp
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
    WHERE et.type_code = 'LHD'
),
truck_operators AS (
    SELECT DISTINCT fp.operator_id
    FROM fact_production fp
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
    WHERE et.type_code = 'TRUCK'
)
SELECT 'ПДМ и самосвал'::text AS category, COUNT(*) AS cnt
FROM (
    SELECT operator_id FROM lhd_operators
    INTERSECT
    SELECT operator_id FROM truck_operators
) x

UNION ALL

SELECT 'Только ПДМ'::text AS category, COUNT(*) AS cnt
FROM (
    SELECT operator_id FROM lhd_operators
    EXCEPT
    SELECT operator_id FROM truck_operators
) x

UNION ALL

SELECT 'Только самосвал'::text AS category, COUNT(*) AS cnt
FROM (
    SELECT operator_id FROM truck_operators
    EXCEPT
    SELECT operator_id FROM lhd_operators
) x;
