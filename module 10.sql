--schema ushakov

SET search_path TO ushakov, public;

--Часть 1. Скалярные подзапросы
--1.1 Оборудование выше средней добычи
SELECT
    e.equipment_name,
    et.type_name,
    ROUND(AVG(fp.tons_mined)::numeric, 2) AS avg_tons
FROM fact_production fp
JOIN dim_equipment e  ON fp.equipment_id = e.equipment_id
JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
GROUP BY e.equipment_name, et.type_name
HAVING AVG(fp.tons_mined) > (
    SELECT AVG(tons_mined)
    FROM fact_production
)
ORDER BY avg_tons DESC;

--1.2 Оператор + отклонение от средней по шахте
SELECT
    o.last_name || ' ' || LEFT(o.first_name, 1) || '.' AS operator_name,
    m.mine_name,
    ROUND(AVG(fp.tons_mined)::numeric, 2) AS avg_tons,

    -- средняя по шахте
    (
        SELECT ROUND(AVG(fp2.tons_mined)::numeric, 2)
        FROM fact_production fp2
        WHERE fp2.mine_id = fp.mine_id
    ) AS mine_avg_tons,

    -- отклонение
    ROUND(
        AVG(fp.tons_mined) -
        (
            SELECT AVG(fp2.tons_mined)
            FROM fact_production fp2
            WHERE fp2.mine_id = fp.mine_id
        )
    , 2) AS deviation

FROM fact_production fp
JOIN dim_operator o ON fp.operator_id = o.operator_id
JOIN dim_mine m     ON fp.mine_id = m.mine_id
WHERE fp.date_id BETWEEN 20240101 AND 20240331
GROUP BY o.last_name, o.first_name, m.mine_name, fp.mine_id
ORDER BY deviation DESC
LIMIT 10;

--Часть 2. Многозначные подзапросы

--2.1 IN — операторы на ПДМ
SELECT DISTINCT
    o.last_name || ' ' || LEFT(o.first_name, 1) || '.' AS operator_name,
    o.position,
    o.qualification
FROM fact_production fp
JOIN dim_operator o ON fp.operator_id = o.operator_id
WHERE fp.equipment_id IN (
    SELECT e.equipment_id
    FROM dim_equipment e
    JOIN dim_equipment_type et 
        ON e.equipment_type_id = et.equipment_type_id
    WHERE et.type_code = 'LHD'
)
ORDER BY operator_name;

--2.2 NOT IN (безопасная версия!)
SELECT m.mine_name, m.mine_code
FROM dim_mine m
WHERE m.mine_id NOT IN (
    SELECT DISTINCT e.mine_id
    FROM fact_equipment_downtime fd
    JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
    WHERE fd.date_id BETWEEN 20240301 AND 20240331
      AND fd.is_planned = FALSE
      AND e.mine_id IS NOT NULL   -- ВАЖНО!
)
AND m.status = 'active';

--2.3 ALL (через MAX — лучше!)
SELECT DISTINCT
    e.equipment_name,
    et.type_name,
    fp.tons_mined
FROM fact_production fp
JOIN dim_equipment e  ON fp.equipment_id = e.equipment_id
JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
WHERE fp.tons_mined > (
    SELECT MAX(fp2.tons_mined)
    FROM fact_production fp2
    JOIN dim_equipment e2 ON fp2.equipment_id = e2.equipment_id
    JOIN dim_equipment_type et2 ON e2.equipment_type_id = et2.equipment_type_id
    WHERE et2.type_code = 'TRUCK'
)
ORDER BY fp.tons_mined DESC;

--Часть 3. Коррелированные подзапросы

--3.1 Максимальная добыча по оборудованию
SELECT
    e.equipment_name,
    d.full_date,
    fp.tons_mined
FROM fact_production fp
JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
JOIN dim_date d      ON fp.date_id = d.date_id
WHERE fp.tons_mined = (
    SELECT MAX(fp2.tons_mined)
    FROM fact_production fp2
    WHERE fp2.equipment_id = fp.equipment_id
)
ORDER BY fp.tons_mined DESC;

--3.2 Выше средней по оборудованию (+20%)
SELECT
    e.equipment_name,
    d.full_date,
    s.shift_name,
    fp.tons_mined,

    ROUND((
        SELECT AVG(fp2.tons_mined)::numeric
        FROM fact_production fp2
        WHERE fp2.equipment_id = fp.equipment_id
    ), 2) AS equip_avg

FROM fact_production fp
JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
JOIN dim_date d      ON fp.date_id = d.date_id
JOIN dim_shift s     ON fp.shift_id = s.shift_id

WHERE fp.tons_mined > (
    SELECT AVG(fp2.tons_mined) * 1.2
    FROM fact_production fp2
    WHERE fp2.equipment_id = fp.equipment_id
)

ORDER BY fp.tons_mined DESC
LIMIT 15;

--Часть 4. EXISTS

--4.1 EXISTS — оборудование с простоями
SELECT
    e.equipment_name,
    et.type_name,
    m.mine_name
FROM dim_equipment e
JOIN dim_equipment_type et ON e.equipment_type_id = et.equipment_type_id
JOIN dim_mine m            ON e.mine_id = m.mine_id
WHERE EXISTS (
    SELECT 1
    FROM fact_equipment_downtime fd
    WHERE fd.equipment_id = e.equipment_id
      AND fd.date_id BETWEEN 20240101 AND 20240331
      AND fd.is_planned = FALSE
)
ORDER BY e.equipment_name;

--4.2 NOT EXISTS — операторы без простоев
SELECT
    o.last_name || ' ' || LEFT(o.first_name, 1) || '.' AS operator_name,
    o.position,
    o.qualification
FROM dim_operator o
WHERE o.status = 'active'
  AND NOT EXISTS (
    SELECT 1
    FROM fact_equipment_downtime fd
    WHERE fd.operator_id = o.operator_id
      AND fd.date_id BETWEEN 20240301 AND 20240331
      AND fd.is_planned = FALSE
)
ORDER BY o.last_name;

--Часть 5. Подзапросы в FROM

--5.1 Топ-3 оператора по шахтам
SELECT *
FROM (
    SELECT
        m.mine_name,
        o.last_name || ' ' || LEFT(o.first_name, 1) || '.' AS operator_name,
        ROUND(SUM(fp.tons_mined), 1) AS total_tons,
        ROW_NUMBER() OVER (
            PARTITION BY fp.mine_id
            ORDER BY SUM(fp.tons_mined) DESC
        ) AS rn
    FROM fact_production fp
    JOIN dim_operator o ON fp.operator_id = o.operator_id
    JOIN dim_mine m     ON fp.mine_id = m.mine_id
    WHERE fp.date_id BETWEEN 20240101 AND 20240331
    GROUP BY fp.mine_id, m.mine_name, o.last_name, o.first_name
) t
WHERE rn <= 3
ORDER BY mine_name, rn;

--5.2 Производство + простои
SELECT
    prod.mine_name,
    prod.total_tons,
    prod.work_hours,
    COALESCE(dt.downtime_hours, 0) AS downtime_hours,

    ROUND(
        prod.work_hours /
        NULLIF(prod.work_hours + COALESCE(dt.downtime_hours, 0), 0) * 100
    , 1) AS availability_pct

FROM (
    SELECT fp.mine_id, m.mine_name,
           ROUND(SUM(fp.tons_mined), 0) AS total_tons,
           ROUND(SUM(fp.operating_hours), 0) AS work_hours
    FROM fact_production fp
    JOIN dim_mine m ON fp.mine_id = m.mine_id
    WHERE fp.date_id BETWEEN 20240101 AND 20240331
    GROUP BY fp.mine_id, m.mine_name
) prod

LEFT JOIN (
    SELECT e.mine_id,
           ROUND(SUM(fd.duration_min) / 60.0, 0) AS downtime_hours
    FROM fact_equipment_downtime fd
    JOIN dim_equipment e ON fd.equipment_id = e.equipment_id
    WHERE fd.date_id BETWEEN 20240101 AND 20240331
    GROUP BY e.mine_id
) dt
ON prod.mine_id = dt.mine_id

ORDER BY availability_pct;