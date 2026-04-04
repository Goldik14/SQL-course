--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- Практическая работа — Модуль 14
-- =========================================

-- Для crosstab
CREATE EXTENSION IF NOT EXISTS tablefunc;

-- =====================================================
-- Часть 1. GROUPING SETS
-- =====================================================

-- 1.1. Базовый GROUPING SETS
SELECT
    m.mine_name,
    s.shift_name,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total_tons,
    COUNT(*) AS records
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_shift s ON fp.shift_id = s.shift_id
WHERE fp.date_id BETWEEN 20240101 AND 20240131
GROUP BY GROUPING SETS (
    (m.mine_name, s.shift_name),
    (m.mine_name),
    (s.shift_name),
    ()
)
ORDER BY
    GROUPING(m.mine_name),
    GROUPING(s.shift_name),
    m.mine_name,
    s.shift_name;

-- 1.2. GROUPING() для маркировки уровней
SELECT
    CASE
        WHEN GROUPING(m.mine_name) = 1 THEN '== ВСЕ ШАХТЫ =='
        ELSE m.mine_name
    END AS mine,
    CASE
        WHEN GROUPING(s.shift_name) = 1 THEN '== ВСЕ СМЕНЫ =='
        ELSE s.shift_name
    END AS shift,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total_tons,
    GROUPING(m.mine_name, s.shift_name) AS grouping_level
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_shift s ON fp.shift_id = s.shift_id
WHERE fp.date_id BETWEEN 20240101 AND 20240131
GROUP BY GROUPING SETS (
    (m.mine_name, s.shift_name),
    (m.mine_name),
    (s.shift_name),
    ()
)
ORDER BY grouping_level, mine, shift;

-- =====================================================
-- Часть 2. ROLLUP
-- =====================================================

-- 2.1. ROLLUP по иерархии шахта -> смена
SELECT
    COALESCE(m.mine_name, '== ИТОГО ==') AS mine,
    COALESCE(s.shift_name, '== Итого по шахте ==') AS shift,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total_tons,
    SUM(fp.trips_count) AS total_trips
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_shift s ON fp.shift_id = s.shift_id
WHERE fp.date_id BETWEEN 20240101 AND 20240131
GROUP BY ROLLUP (m.mine_name, s.shift_name)
ORDER BY
    GROUPING(m.mine_name),
    m.mine_name,
    GROUPING(s.shift_name),
    s.shift_name;

-- 2.2. ROLLUP по временной иерархии
SELECT
    COALESCE(d.year::text, 'ИТОГО') AS year,
    COALESCE('Q' || d.quarter::text, 'Итого за год') AS quarter,
    COALESCE(d.month_name, 'Итого за квартал') AS month,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total_tons
FROM fact_production fp
JOIN dim_date d ON fp.date_id = d.date_id
WHERE d.year = 2024
  AND fp.mine_id = 1
GROUP BY ROLLUP (d.year, d.quarter, d.month_name)
ORDER BY
    GROUPING(d.year),
    d.year,
    GROUPING(d.quarter),
    d.quarter,
    GROUPING(d.month_name),
    d.month_name;

-- =====================================================
-- Часть 3. CUBE
-- =====================================================

-- 3.1. CUBE по шахте и типу оборудования
SELECT
    CASE
        WHEN GROUPING(m.mine_name) = 1 THEN '== ВСЕ =='
        ELSE m.mine_name
    END AS mine,
    CASE
        WHEN GROUPING(et.type_name) = 1 THEN '== ВСЕ =='
        ELSE et.type_name
    END AS equip_type,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total_tons,
    ROUND(AVG(fp.tons_mined)::numeric, 2) AS avg_tons,
    COUNT(DISTINCT fp.equipment_id) AS equip_count
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
WHERE fp.date_id BETWEEN 20240101 AND 20240331
GROUP BY CUBE (m.mine_name, et.type_name)
ORDER BY
    GROUPING(m.mine_name),
    GROUPING(et.type_name),
    m.mine_name,
    et.type_name;

-- =====================================================
-- Часть 4. PIVOT / UNPIVOT
-- =====================================================

-- 4.1. Условная агрегация (ручной PIVOT)
SELECT
    m.mine_name,
    ROUND(SUM(CASE WHEN d.month = 1 THEN fp.tons_mined END)::numeric, 0) AS jan,
    ROUND(SUM(CASE WHEN d.month = 2 THEN fp.tons_mined END)::numeric, 0) AS feb,
    ROUND(SUM(CASE WHEN d.month = 3 THEN fp.tons_mined END)::numeric, 0) AS mar,
    ROUND(SUM(CASE WHEN d.month = 4 THEN fp.tons_mined END)::numeric, 0) AS apr,
    ROUND(SUM(CASE WHEN d.month = 5 THEN fp.tons_mined END)::numeric, 0) AS may,
    ROUND(SUM(CASE WHEN d.month = 6 THEN fp.tons_mined END)::numeric, 0) AS jun,
    ROUND(SUM(fp.tons_mined)::numeric, 0) AS total
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_date d ON fp.date_id = d.date_id
WHERE d.year = 2024
  AND d.month <= 6
GROUP BY m.mine_name
ORDER BY m.mine_name;

-- 4.2. crosstab
SELECT *
FROM crosstab(
    $$
    SELECT
        m.mine_name,
        s.shift_name,
        ROUND(SUM(fp.tons_mined)::numeric, 0)::text
    FROM fact_production fp
    JOIN dim_mine m ON fp.mine_id = m.mine_id
    JOIN dim_shift s ON fp.shift_id = s.shift_id
    WHERE fp.date_id BETWEEN 20240101 AND 20240131
    GROUP BY m.mine_name, s.shift_name
    ORDER BY m.mine_name, s.shift_name
    $$,
    $$
    SELECT DISTINCT shift_name
    FROM dim_shift
    ORDER BY shift_name
    $$
) AS ct(
    mine_name varchar,
    day_shift text,
    night_shift text
);

-- 4.3. UNPIVOT через LATERAL + VALUES
WITH wide_data AS (
    SELECT
        e.equipment_name,
        ROUND(SUM(fp.tons_mined)::numeric, 0) AS tons,
        SUM(fp.trips_count) AS trips,
        ROUND(SUM(fp.fuel_consumed_l)::numeric, 0) AS fuel_liters,
        ROUND(SUM(fp.operating_hours)::numeric, 1) AS hours
    FROM fact_production fp
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    WHERE fp.date_id BETWEEN 20240101 AND 20240131
    GROUP BY e.equipment_name
)
SELECT
    w.equipment_name,
    u.metric_name,
    u.metric_value
FROM wide_data w
CROSS JOIN LATERAL (
    VALUES
        ('Добыча (тонн)', w.tons::numeric),
        ('Рейсы', w.trips::numeric),
        ('Топливо (л)', w.fuel_liters::numeric),
        ('Рабочие часы', w.hours::numeric)
) AS u(metric_name, metric_value)
ORDER BY w.equipment_name, u.metric_name;