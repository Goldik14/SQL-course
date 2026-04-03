--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- Практическая работа — Модуль 13
-- Использование оконных функций
-- PostgreSQL / База «Руда+»
-- =========================================

-- =========================================
-- Часть 1. OVER(), PARTITION BY, ORDER BY
-- =========================================

-- 1.1 OVER() без параметров — глобальный агрегат
SELECT
    e.equipment_name,
    fp.tons_mined,
    SUM(fp.tons_mined) OVER () AS grand_total,
    ROUND(
        fp.tons_mined * 100.0
        / NULLIF(SUM(fp.tons_mined) OVER (), 0),
        2
    ) AS pct_of_total
FROM fact_production fp
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
WHERE fp.date_id = 20240115
  AND fp.shift_id = 1
ORDER BY e.equipment_name;

-- 1.2 PARTITION BY — разбивка по группам
SELECT
    e.equipment_name,
    m.mine_name,
    fp.tons_mined,
    SUM(fp.tons_mined) OVER (PARTITION BY fp.mine_id) AS mine_total,
    ROUND(
        fp.tons_mined * 100.0
        / NULLIF(SUM(fp.tons_mined) OVER (PARTITION BY fp.mine_id), 0),
        1
    ) AS pct_of_mine,
    COUNT(*) OVER (PARTITION BY fp.mine_id) AS equipment_count_in_mine
FROM fact_production fp
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
JOIN dim_mine m ON m.mine_id = fp.mine_id
WHERE fp.date_id = 20240115
  AND fp.shift_id = 1
ORDER BY m.mine_name, fp.tons_mined DESC;

-- 1.3 PARTITION BY с несколькими столбцами
SELECT
    m.mine_name,
    s.shift_name,
    e.equipment_name,
    fp.tons_mined,
    SUM(fp.tons_mined) OVER (
        PARTITION BY fp.mine_id, fp.shift_id
    ) AS mine_shift_total,
    ROUND(
        AVG(fp.tons_mined) OVER (
            PARTITION BY fp.mine_id, fp.shift_id
        )::numeric,
        2
    ) AS mine_shift_avg
FROM fact_production fp
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
JOIN dim_mine m ON m.mine_id = fp.mine_id
JOIN dim_shift s ON s.shift_id = fp.shift_id
WHERE fp.date_id = 20240115
ORDER BY m.mine_name, s.shift_name, fp.tons_mined DESC;

-- 1.4 ORDER BY в окне — нарастающий итог
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    SUM(SUM(fp.tons_mined)) OVER (
        ORDER BY d.full_date
    ) AS running_total
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month = 1
GROUP BY d.full_date
ORDER BY d.full_date;

-- =========================================
-- Часть 2. ROWS / RANGE BETWEEN
-- =========================================

-- 2.1 Скользящее среднее за 7 и 15 дней
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    ROUND(
        AVG(SUM(fp.tons_mined)) OVER (
            ORDER BY d.full_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        )::numeric,
        2
    ) AS ma_7d,
    ROUND(
        AVG(SUM(fp.tons_mined)) OVER (
            ORDER BY d.full_date
            ROWS BETWEEN 14 PRECEDING AND CURRENT ROW
        )::numeric,
        2
    ) AS ma_15d
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.quarter = 1
GROUP BY d.full_date
ORDER BY d.full_date;

-- 2.2 Центрированное скользящее среднее
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    ROUND(
        AVG(SUM(fp.tons_mined)) OVER (
            ORDER BY d.full_date
            ROWS BETWEEN 3 PRECEDING AND 3 FOLLOWING
        )::numeric,
        2
    ) AS centered_ma_7d
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month = 1
GROUP BY d.full_date
ORDER BY d.full_date;

-- 2.3 Скользящие min/max и размах
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    MIN(SUM(fp.tons_mined)) OVER w7 AS min_7d,
    MAX(SUM(fp.tons_mined)) OVER w7 AS max_7d,
    MAX(SUM(fp.tons_mined)) OVER w7
      - MIN(SUM(fp.tons_mined)) OVER w7 AS range_7d
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month <= 2
GROUP BY d.full_date
WINDOW w7 AS (
    ORDER BY d.full_date
    ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
)
ORDER BY d.full_date;

-- 2.4 Различие ROWS и RANGE
SELECT
    d.full_date,
    s.shift_name,
    SUM(fp.tons_mined) AS shift_tons,
    SUM(SUM(fp.tons_mined)) OVER (
        ORDER BY d.full_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_total_rows,
    SUM(SUM(fp.tons_mined)) OVER (
        ORDER BY d.full_date
        RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_total_range
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
JOIN dim_shift s ON s.shift_id = fp.shift_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month = 1
GROUP BY d.full_date, s.shift_id, s.shift_name
ORDER BY d.full_date, s.shift_id;

-- =========================================
-- Часть 3. Агрегатные оконные функции
-- =========================================

-- 3.1 Доля оператора и нарастающий процент
SELECT
    o.last_name || ' ' || LEFT(o.first_name, 1) || '.' AS operator,
    SUM(fp.tons_mined) AS total_tons,
    ROUND(
        SUM(fp.tons_mined) * 100.0
        / NULLIF(SUM(SUM(fp.tons_mined)) OVER (), 0),
        1
    ) AS pct_total,
    ROUND(
        SUM(SUM(fp.tons_mined)) OVER (
            ORDER BY SUM(fp.tons_mined) DESC
        ) * 100.0
        / NULLIF(SUM(SUM(fp.tons_mined)) OVER (), 0),
        1
    ) AS cumulative_pct
FROM fact_production fp
JOIN dim_operator o ON o.operator_id = fp.operator_id
WHERE fp.date_id BETWEEN 20240101 AND 20240131
GROUP BY o.operator_id, o.last_name, o.first_name
ORDER BY total_tons DESC;

-- 3.2 Сравнение с средним по типу оборудования
SELECT
    e.equipment_name,
    et.type_name,
    SUM(fp.tons_mined) AS total_tons,
    ROUND(
        AVG(SUM(fp.tons_mined)) OVER (
            PARTITION BY e.equipment_type_id
        )::numeric,
        2
    ) AS avg_for_type,
    ROUND(
        (
            SUM(fp.tons_mined)
            - AVG(SUM(fp.tons_mined)) OVER (
                PARTITION BY e.equipment_type_id
            )
        )::numeric,
        2
    ) AS diff_from_avg,
    CASE
        WHEN SUM(fp.tons_mined) > AVG(SUM(fp.tons_mined))
            OVER (PARTITION BY e.equipment_type_id)
            THEN 'Выше среднего'
        ELSE 'Ниже среднего'
    END AS performance
FROM fact_production fp
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
JOIN dim_equipment_type et ON et.equipment_type_id = e.equipment_type_id
WHERE fp.date_id BETWEEN 20240101 AND 20240331
GROUP BY e.equipment_id, e.equipment_name,
         e.equipment_type_id, et.type_name
ORDER BY et.type_name, total_tons DESC;

-- =========================================
-- Часть 4. Ранжирование
-- =========================================

-- 4.1 Сравнение ROW_NUMBER / RANK / DENSE_RANK / NTILE
SELECT
    o.last_name,
    SUM(fp.tons_mined) AS total_tons,
    ROW_NUMBER() OVER (ORDER BY SUM(fp.tons_mined) DESC) AS row_num,
    RANK()       OVER (ORDER BY SUM(fp.tons_mined) DESC) AS rank_val,
    DENSE_RANK() OVER (ORDER BY SUM(fp.tons_mined) DESC) AS dense_rank_val,
    NTILE(3)     OVER (ORDER BY SUM(fp.tons_mined) DESC) AS tercile
FROM fact_production fp
JOIN dim_operator o ON o.operator_id = fp.operator_id
WHERE fp.date_id BETWEEN 20240101 AND 20240131
GROUP BY o.operator_id, o.last_name
ORDER BY total_tons DESC;

-- 4.2 ТОП-3 дня по добыче для каждого оборудования
WITH daily AS (
    SELECT
        fp.equipment_id,
        e.equipment_name,
        d.full_date,
        SUM(fp.tons_mined) AS daily_tons,
        ROW_NUMBER() OVER (
            PARTITION BY fp.equipment_id
            ORDER BY SUM(fp.tons_mined) DESC
        ) AS rn
    FROM fact_production fp
    JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
    JOIN dim_date d ON d.date_id = fp.date_id
    WHERE d.year = 2024
    GROUP BY fp.equipment_id, e.equipment_name, d.full_date
)
SELECT
    equipment_name,
    full_date,
    daily_tons
FROM daily
WHERE rn <= 3
ORDER BY equipment_name, rn;

-- 4.3 NTILE — сегментация по эффективности
WITH equip_stats AS (
    SELECT
        e.equipment_name,
        et.type_name,
        ROUND(
            AVG(fp.tons_mined / NULLIF(fp.operating_hours, 0))::numeric,
            2
        ) AS tons_per_hour,
        NTILE(4) OVER (
            ORDER BY AVG(fp.tons_mined / NULLIF(fp.operating_hours, 0)) DESC
        ) AS efficiency_quartile
    FROM fact_production fp
    JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
    JOIN dim_equipment_type et ON et.equipment_type_id = e.equipment_type_id
    WHERE fp.date_id BETWEEN 20240101 AND 20240630
    GROUP BY e.equipment_id, e.equipment_name, et.type_name
)
SELECT
    equipment_name,
    type_name,
    tons_per_hour,
    efficiency_quartile,
    CASE efficiency_quartile
        WHEN 1 THEN 'Высокая эффективность'
        WHEN 2 THEN 'Выше среднего'
        WHEN 3 THEN 'Ниже среднего'
        WHEN 4 THEN 'Требует внимания'
    END AS efficiency_category
FROM equip_stats
ORDER BY efficiency_quartile, tons_per_hour DESC;

-- =========================================
-- Часть 5. Функции смещения
-- =========================================

-- 5.1 LAG — сравнение с предыдущим днём
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS today_tons,
    LAG(SUM(fp.tons_mined), 1) OVER (ORDER BY d.full_date) AS yesterday_tons,
    LAG(SUM(fp.tons_mined), 7) OVER (ORDER BY d.full_date) AS week_ago_tons,
    ROUND(
        (
            (SUM(fp.tons_mined)
             - LAG(SUM(fp.tons_mined), 1) OVER (ORDER BY d.full_date))
            * 100.0
            / NULLIF(LAG(SUM(fp.tons_mined), 1) OVER (ORDER BY d.full_date), 0)
        )::numeric,
        1
    ) AS day_over_day_pct
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month = 1
GROUP BY d.full_date
ORDER BY d.full_date;

-- 5.2 LEAD — следующий плановый простой
SELECT
    e.equipment_name,
    d.full_date AS downtime_date,
    dr.reason_name,
    fd.duration_min,
    LEAD(d.full_date, 1) OVER (
        PARTITION BY fd.equipment_id
        ORDER BY d.full_date
    ) AS next_downtime_date,
    LEAD(d.full_date, 1) OVER (
        PARTITION BY fd.equipment_id
        ORDER BY d.full_date
    ) - d.full_date AS days_between
FROM fact_equipment_downtime fd
JOIN dim_equipment e ON e.equipment_id = fd.equipment_id
JOIN dim_date d ON d.date_id = fd.date_id
JOIN dim_downtime_reason dr ON dr.reason_id = fd.reason_id
WHERE fd.is_planned = TRUE
  AND dr.reason_code = 'MAINT_PLAN'
ORDER BY e.equipment_name, d.full_date;

-- 5.3 FIRST_VALUE и LAST_VALUE
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    FIRST_VALUE(SUM(fp.tons_mined)) OVER (
        PARTITION BY d.month
        ORDER BY d.full_date
    ) AS first_day_tons,
    LAST_VALUE(SUM(fp.tons_mined)) OVER (
        PARTITION BY d.month
        ORDER BY d.full_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS last_day_tons,
    FIRST_VALUE(d.full_date) OVER (
        PARTITION BY d.month
        ORDER BY SUM(fp.tons_mined) DESC
        ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING
    ) AS best_day_date
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month <= 3
GROUP BY d.full_date, d.month
ORDER BY d.full_date;

-- =========================================
-- Часть 6. Статистические оконные функции
-- =========================================

-- 6.1 PERCENT_RANK и CUME_DIST
SELECT
    o.last_name,
    et.type_name,
    ROUND(
        AVG(fp.tons_mined / NULLIF(fp.operating_hours, 0))::numeric,
        2
    ) AS tons_per_hour,
    ROUND(
        PERCENT_RANK() OVER (
            PARTITION BY e.equipment_type_id
            ORDER BY AVG(fp.tons_mined / NULLIF(fp.operating_hours, 0))
        )::numeric,
        3
    ) AS pct_rank,
    ROUND(
        CUME_DIST() OVER (
            PARTITION BY e.equipment_type_id
            ORDER BY AVG(fp.tons_mined / NULLIF(fp.operating_hours, 0))
        )::numeric,
        3
    ) AS cume_dist
FROM fact_production fp
JOIN dim_operator o ON o.operator_id = fp.operator_id
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
JOIN dim_equipment_type et ON et.equipment_type_id = e.equipment_type_id
WHERE fp.date_id BETWEEN 20240101 AND 20240630
GROUP BY o.operator_id, o.last_name,
         e.equipment_type_id, et.type_name
ORDER BY et.type_name, tons_per_hour DESC;

-- 6.2 PERCENTILE_CONT — медиана и квартили
SELECT
    m.mine_name,
    COUNT(*) AS samples_count,
    ROUND(AVG(fq.fe_content)::numeric, 2) AS avg_fe,
    ROUND(
        PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY fq.fe_content)::numeric,
        2
    ) AS q1,
    ROUND(
        PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY fq.fe_content)::numeric,
        2
    ) AS median,
    ROUND(
        PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY fq.fe_content)::numeric,
        2
    ) AS q3,
    ROUND(
        PERCENTILE_DISC(0.90) WITHIN GROUP (ORDER BY fq.fe_content)::numeric,
        2
    ) AS p90
FROM fact_ore_quality fq
JOIN dim_mine m ON m.mine_id = fq.mine_id
WHERE fq.date_id BETWEEN 20240101 AND 20240630
GROUP BY m.mine_id, m.mine_name
ORDER BY m.mine_name;

-- =========================================
-- Часть 7. Именованные окна
-- =========================================

-- 7.1 Несколько именованных окон
SELECT
    d.full_date,
    SUM(fp.tons_mined) AS daily_tons,
    ROUND(AVG(SUM(fp.tons_mined)) OVER w7::numeric, 2) AS avg_7d,
    MIN(SUM(fp.tons_mined)) OVER w7 AS min_7d,
    MAX(SUM(fp.tons_mined)) OVER w7 AS max_7d,
    ROUND(AVG(SUM(fp.tons_mined)) OVER w30::numeric, 2) AS avg_30d,
    SUM(SUM(fp.tons_mined)) OVER w_cum AS running_total
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.quarter = 1
GROUP BY d.full_date
WINDOW
    w7 AS (
        ORDER BY d.full_date
        ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
    ),
    w30 AS (
        ORDER BY d.full_date
        ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
    ),
    w_cum AS (
        ORDER BY d.full_date
    )
ORDER BY d.full_date;

-- 7.2 Наследование окон
SELECT
    d.full_date,
    e.equipment_name,
    SUM(fp.tons_mined) AS daily_tons,
    SUM(SUM(fp.tons_mined)) OVER (
        base_w ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_total,
    ROUND(
        AVG(SUM(fp.tons_mined)) OVER (
            base_w ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        )::numeric,
        2
    ) AS avg_7d
FROM fact_production fp
JOIN dim_date d ON d.date_id = fp.date_id
JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
WHERE fp.mine_id = 1
  AND d.year = 2024
  AND d.month = 1
GROUP BY d.full_date, fp.equipment_id, e.equipment_name
WINDOW base_w AS (
    PARTITION BY fp.equipment_id
    ORDER BY d.full_date
)
ORDER BY fp.equipment_id, d.full_date;

-- =========================================
-- Часть 8. Комплексный пример для дашборда
-- =========================================

WITH daily_stats AS (
    SELECT
        d.full_date,
        fp.equipment_id,
        e.equipment_name,
        SUM(fp.operating_hours) AS work_hours,
        SUM(fp.tons_mined) AS tons,
        SUM(fp.fuel_consumed_l) AS fuel
    FROM fact_production fp
    JOIN dim_date d ON d.date_id = fp.date_id
    JOIN dim_equipment e ON e.equipment_id = fp.equipment_id
    WHERE d.year = 2024
      AND d.month = 1
      AND fp.mine_id = 1
    GROUP BY d.full_date, fp.equipment_id, e.equipment_name
)
SELECT
    full_date,
    equipment_name,
    tons,
    RANK() OVER (
        PARTITION BY full_date
        ORDER BY tons DESC
    ) AS daily_rank,
    ROUND(
        AVG(tons / NULLIF(work_hours, 0)) OVER (
            PARTITION BY equipment_id
            ORDER BY full_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        )::numeric,
        2
    ) AS avg_productivity_7d,
    LAG(tons) OVER (
        PARTITION BY equipment_id
        ORDER BY full_date
    ) AS prev_day_tons,
    CASE
        WHEN tons > LAG(tons) OVER (
            PARTITION BY equipment_id
            ORDER BY full_date
        ) THEN 'рост'
        WHEN tons < LAG(tons) OVER (
            PARTITION BY equipment_id
            ORDER BY full_date
        ) THEN 'снижение'
        ELSE 'без изменений'
    END AS trend,
    SUM(tons) OVER (
        PARTITION BY equipment_id
        ORDER BY full_date
    ) AS cumulative_tons
FROM daily_stats
ORDER BY full_date, daily_rank;