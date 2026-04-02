--schema ushakov

SET search_path TO ushakov, public;

--Часть 1 — VIEW представления

--1.1 Сводка по шахтам
CREATE OR REPLACE VIEW ushakov.v_mine_monthly_production AS
SELECT
    m.mine_name,
    d.year,
    d.month,
    d.month_name,
    d.year_month,
    COUNT(*) AS records_count,
    SUM(fp.tons_mined) AS total_tons_mined,
    SUM(fp.tons_transported) AS total_tons_transported,
    SUM(fp.trips_count) AS total_trips,
    ROUND(AVG(fp.tons_mined)::numeric, 2) AS avg_tons_per_shift,
    SUM(fp.fuel_consumed_l) AS total_fuel,
    SUM(fp.operating_hours) AS total_hours
FROM fact_production fp
JOIN dim_mine m ON fp.mine_id = m.mine_id
JOIN dim_date d ON fp.date_id = d.date_id
GROUP BY m.mine_name, d.year, d.month, d.month_name, d.year_month;

--проверка
SELECT *
FROM ushakov.v_mine_monthly_production
ORDER BY mine_name, year_month;

--1.2 Анонимизация операторов
CREATE OR REPLACE VIEW ushakov.v_operator_anonymous AS
SELECT
    operator_id,
    tab_number,
    LEFT(last_name, 1) || '.' AS last_initial,
    LEFT(first_name, 1) || '.' AS first_initial,
    position,
    qualification,
    mine_id,
    status
FROM dim_operator;

--1.3 VIEW с защитой
CREATE OR REPLACE VIEW ushakov.v_active_equipment AS
SELECT
    equipment_id,
    equipment_name,
    inventory_number,
    equipment_type_id,
    mine_id,
    manufacturer,
    model,
    status
FROM dim_equipment
WHERE status = 'active'
WITH CHECK OPTION;

--Часть 2 — MATERIALIZED VIEW

--2.1 Материализованное представление
CREATE MATERIALIZED VIEW ushakov.mv_daily_ore_quality_summary AS
SELECT
    d.full_date,
    d.year_month,
    m.mine_name,
    sh.shaft_name,
    g.grade_name,
    COUNT(*) AS samples_count,
    ROUND(AVG(q.fe_content)::numeric, 2) AS avg_fe_content,
    ROUND(MIN(q.fe_content)::numeric, 2) AS min_fe_content,
    ROUND(MAX(q.fe_content)::numeric, 2) AS max_fe_content,
    ROUND(AVG(q.sio2_content)::numeric, 2) AS avg_sio2,
    ROUND(AVG(q.moisture)::numeric, 2) AS avg_moisture
FROM fact_ore_quality q
JOIN dim_date d ON q.date_id = d.date_id
JOIN dim_mine m ON q.mine_id = m.mine_id
JOIN dim_shaft sh ON q.shaft_id = sh.shaft_id
LEFT JOIN dim_ore_grade g ON q.ore_grade_id = g.ore_grade_id
GROUP BY d.full_date, d.year_month, m.mine_name, sh.shaft_name, g.grade_name;


CREATE INDEX idx_mv_date 
ON ushakov.mv_daily_ore_quality_summary(full_date);

CREATE UNIQUE INDEX idx_mv_unique
ON ushakov.mv_daily_ore_quality_summary(
    full_date,
    mine_name,
    shaft_name,
    COALESCE(grade_name, '')
);

REFRESH MATERIALIZED VIEW CONCURRENTLY ushakov.mv_daily_ore_quality_summary;

--Часть 3 — Табличные функции

--3.1 Функция добычи
CREATE OR REPLACE FUNCTION ushakov.fn_mine_production_report(
    p_mine_id   INT,
    p_date_from INT,
    p_date_to   INT
)
RETURNS TABLE (
    shift_name      VARCHAR,
    operator_name   TEXT,
    equipment_name  VARCHAR,
    total_tons      NUMERIC,
    total_trips     BIGINT,
    avg_fuel_l      NUMERIC,
    total_hours     NUMERIC
) AS $$
BEGIN
    RETURN QUERY
    SELECT
        s.shift_name,
        (o.last_name || ' ' || LEFT(o.first_name, 1) || '.')::TEXT,
        e.equipment_name,
        ROUND(SUM(fp.tons_mined)::numeric, 1),
        SUM(fp.trips_count),
        ROUND(AVG(fp.fuel_consumed_l)::numeric, 1),
        ROUND(SUM(fp.operating_hours)::numeric, 1)
    FROM fact_production fp
    JOIN dim_shift s ON fp.shift_id = s.shift_id
    JOIN dim_operator o ON fp.operator_id = o.operator_id
    JOIN dim_equipment e ON fp.equipment_id = e.equipment_id
    WHERE fp.mine_id = p_mine_id
      AND fp.date_id BETWEEN p_date_from AND p_date_to
    GROUP BY s.shift_name, o.last_name, o.first_name, e.equipment_name
    ORDER BY total_tons DESC;
END;
$$ LANGUAGE plpgsql;

SELECT *
FROM ushakov.fn_mine_production_report(1, 20240101, 20240131);

--3.3 SQL-функция
CREATE OR REPLACE FUNCTION ushakov.fn_downtime_summary(
    p_date_from INT,
    p_date_to   INT
)
RETURNS TABLE (
    reason_name     VARCHAR,
    category        VARCHAR,
    events_count    BIGINT,
    total_hours     NUMERIC,
    avg_duration_h  NUMERIC
) AS $$
SELECT
    dr.reason_name,
    dr.category,
    COUNT(*),
    ROUND(SUM(dt.duration_min) / 60.0, 1),
    ROUND(AVG(dt.duration_min) / 60.0, 2)
FROM fact_equipment_downtime dt
JOIN dim_downtime_reason dr ON dt.reason_id = dr.reason_id
WHERE dt.date_id BETWEEN p_date_from AND p_date_to
GROUP BY dr.reason_name, dr.category
ORDER BY 4 DESC;  
$$ LANGUAGE sql;

--Часть 4 — CTE

--4.1 Итоговый отчёт
WITH production_summary AS (
    SELECT
        mine_id,
        SUM(tons_mined) AS total_tons,
        SUM(operating_hours) AS work_hours,
        COUNT(DISTINCT equipment_id) AS equipment_used
    FROM fact_production
    WHERE date_id BETWEEN 20240101 AND 20240331
    GROUP BY mine_id
),
downtime_summary AS (
    SELECT
        e.mine_id,
        SUM(dt.duration_min) / 60.0 AS downtime_hours
    FROM fact_equipment_downtime dt
    JOIN dim_equipment e ON dt.equipment_id = e.equipment_id
    WHERE dt.date_id BETWEEN 20240101 AND 20240331
    GROUP BY e.mine_id
)
SELECT
    m.mine_name,
    ROUND(p.total_tons, 0),
    p.equipment_used,
    ROUND(p.work_hours, 0),
    ROUND(COALESCE(d.downtime_hours, 0), 0),
    ROUND(
        p.work_hours /
        NULLIF(p.work_hours + COALESCE(d.downtime_hours, 0), 0) * 100,
        1
    ) AS availability_pct
FROM production_summary p
JOIN dim_mine m ON p.mine_id = m.mine_id
LEFT JOIN downtime_summary d ON p.mine_id = d.mine_id;