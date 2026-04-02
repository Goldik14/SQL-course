--schema ushakov

SET search_path TO ushakov, public;

--Часть 1. Математические функции

--1.1 Округление
SELECT
    sample_number,
    fe_content,
    ROUND(fe_content, 1)  AS fe_round_1,
    CEIL(fe_content)      AS fe_ceil,
    FLOOR(fe_content)     AS fe_floor,
    TRUNC(fe_content, 0)  AS fe_trunc
FROM fact_ore_quality
WHERE date_id = 20240315
ORDER BY fe_content DESC
LIMIT 5;

--1.2 Отклонение от 60%
SELECT
    sample_number,
    fe_content,
    fe_content - 60.0      AS deviation,
    ABS(fe_content - 60.0) AS abs_deviation,
    SIGN(fe_content - 60.0) AS direction,
    CASE SIGN(fe_content - 60.0)
        WHEN  1 THEN 'Выше нормы'
        WHEN  0 THEN 'В норме'
        WHEN -1 THEN 'Ниже нормы'
    END AS status
FROM fact_ore_quality
WHERE date_id BETWEEN 20240301 AND 20240331
ORDER BY abs_deviation DESC
LIMIT 10;

--1.3 POWER и SQRT
SELECT
    sample_number,
    fe_content,
    POWER(fe_content - 60.0, 2) AS squared_deviation,
    ROUND(SQRT(POWER(fe_content - 60.0, 2)), 2) AS root_squared
FROM fact_ore_quality
WHERE date_id = 20240315;

--Часть 2. Агрегаты

--2.1 Сводка добычи
SELECT
    COUNT(*)                     AS total_records,
    COUNT(DISTINCT equipment_id) AS unique_equipment,
    SUM(tons_mined)              AS total_tons,
    ROUND(AVG(tons_mined), 2)    AS avg_tons,
    MIN(tons_mined)              AS min_tons,
    MAX(tons_mined)              AS max_tons
FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240331;

--2.2 STRING_AGG
SELECT
    m.mine_name,
    STRING_AGG(e.equipment_name, ', ' ORDER BY e.equipment_name) AS equipment_list,
    COUNT(*) AS total
FROM dim_equipment e
JOIN dim_mine m ON e.mine_id = m.mine_id
WHERE e.status = 'active'
GROUP BY m.mine_name;

--2.3 FILTER (условные агрегаты)
SELECT
    d.full_date,
    COUNT(*) FILTER (WHERE fp.shift_id = 1) AS shift_1_count,
    COUNT(*) FILTER (WHERE fp.shift_id = 2) AS shift_2_count,
    SUM(fp.tons_mined) FILTER (WHERE fp.shift_id = 1) AS tons_shift_1,
    SUM(fp.tons_mined) FILTER (WHERE fp.shift_id = 2) AS tons_shift_2
FROM fact_production fp
JOIN dim_date d ON fp.date_id = d.date_id
WHERE d.year = 2024 AND d.month = 3
GROUP BY d.full_date
ORDER BY d.full_date
LIMIT 5;

--2.4 Статистика
SELECT
    ROUND(STDDEV(fe_content)::numeric, 3) AS std_dev,
    ROUND(VARIANCE(fe_content)::numeric, 3) AS variance,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY fe_content)::numeric, 2) AS median_fe,
    ROUND(PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY fe_content)::numeric, 2) AS perc_90
FROM fact_ore_quality
WHERE date_id BETWEEN 20240301 AND 20240331;

--Часть 3. Преобразование типов
--3.1 CAST и ::
SELECT
    CAST(date_id AS VARCHAR)    AS date_str,
    CAST('123.45' AS NUMERIC)   AS num_value,
    CAST(tons_mined AS INTEGER) AS tons_int
FROM fact_production
LIMIT 3;

SELECT
    date_id::VARCHAR,
    '123.45'::NUMERIC,
    tons_mined::INTEGER
FROM fact_production
LIMIT 3;

--3.2 TO_DATE / TO_CHAR
SELECT TO_DATE('15.03.2024', 'DD.MM.YYYY');

SELECT TO_CHAR(12345.678, 'FM999G999D00');

SELECT TO_CHAR(NOW(), 'DD.MM.YYYY HH24:MI');

SELECT
    date_id,
    TO_DATE(date_id::VARCHAR, 'YYYYMMDD') AS real_date,
    TO_CHAR(TO_DATE(date_id::VARCHAR, 'YYYYMMDD'), 'DD Mon YYYY') AS formatted
FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240305
GROUP BY date_id
ORDER BY date_id;

--3.3 Явное vs неявное
SELECT 'Добыто: ' || tons_mined || ' тонн'
FROM fact_production LIMIT 1;

SELECT 'Добыто: ' || CAST(tons_mined AS VARCHAR) || ' тонн'
FROM fact_production LIMIT 1;

SELECT '10'::INTEGER + 5 AS result;

--Часть 4. CASE / логика

--4.1 Классификация руды
SELECT
    sample_number,
    fe_content,
    CASE
        WHEN fe_content >= 65 THEN 'Богатая руда'
        WHEN fe_content >= 55 THEN 'Средняя руда'
        WHEN fe_content >= 45 THEN 'Бедная руда'
        ELSE 'Забалансовая'
    END AS ore_category,
    CASE
        WHEN fe_content >= 60 THEN 'Соответствует'
        ELSE 'Не соответствует'
    END AS meets_target
FROM fact_ore_quality
WHERE date_id = 20240315
ORDER BY fe_content DESC;

--4.2 CASE внутри агрегатов
SELECT
    d.full_date,
    SUM(CASE WHEN oq.fe_content >= 60 THEN 1 ELSE 0 END) AS good_samples,
    SUM(CASE WHEN oq.fe_content < 60 THEN 1 ELSE 0 END) AS poor_samples,
    ROUND(
        100.0 * SUM(CASE WHEN oq.fe_content >= 60 THEN 1 ELSE 0 END)
        / NULLIF(COUNT(*), 0), 1
    ) AS good_pct
FROM fact_ore_quality oq
JOIN dim_date d ON oq.date_id = d.date_id
WHERE d.year = 2024 AND d.month = 3
GROUP BY d.full_date
ORDER BY d.full_date;

--4.3 COALESCE / NULLIF
SELECT
    sample_number,
    fe_content,
    COALESCE(sio2_content, 0),
    COALESCE(al2o3_content, 0)
FROM fact_ore_quality
WHERE date_id = 20240315;

SELECT
    equipment_id,
    ROUND(
        tons_transported / NULLIF(trips_count, 0), 2
    )
FROM fact_production
WHERE date_id = 20240315;

SELECT
    COALESCE(
        ROUND(tons_transported / NULLIF(trips_count, 0), 2),
        0
    )
FROM fact_production
WHERE date_id = 20240315;

--4.4 GREATEST / LEAST
SELECT
    sample_number,
    fe_content,
    GREATEST(COALESCE(sio2_content, 0), COALESCE(al2o3_content, 0)) AS max_impurity,
    GREATEST(LEAST(fe_content, 70.0), 40.0) AS fe_clamped
FROM fact_ore_quality
WHERE date_id = 20240315;

--Часть 5. NULL
--5.1 Подсчёт NULL
SELECT
    COUNT(*) AS total_rows,
    COUNT(sio2_content) AS with_sio2,
    COUNT(*) - COUNT(sio2_content) AS null_sio2,
    ROUND(100.0 * (COUNT(*) - COUNT(sio2_content)) / COUNT(*), 1) AS null_pct
FROM fact_ore_quality;

--5.2 Незавершённые простои
SELECT fd.downtime_id, e.equipment_name, fd.start_time
FROM fact_equipment_downtime fd
JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
WHERE fd.end_time IS NULL;

--5.3 Ловушки NULL
SELECT
    CASE WHEN NULL = NULL THEN 'TRUE' ELSE 'FALSE' END,
    CASE WHEN NULL IS NULL THEN 'TRUE' ELSE 'FALSE' END;

SELECT
    5 + NULL,
    COALESCE(5 + NULL, 0);