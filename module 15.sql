--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- Практическая работа — Модуль 15
-- =========================================

-- =====================================================
-- Часть 1. Скалярная функция — расчёт KPI
-- =====================================================

-- 1.1. Функция классификации руды
CREATE OR REPLACE FUNCTION classify_ore_quality(
    p_fe_content NUMERIC
)
RETURNS VARCHAR
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_fe_content >= 65 THEN
        RETURN 'Высший сорт (богатая руда)';
    ELSIF p_fe_content >= 55 THEN
        RETURN 'Первый сорт';
    ELSIF p_fe_content >= 45 THEN
        RETURN 'Второй сорт';
    ELSIF p_fe_content >= 30 THEN
        RETURN 'Третий сорт (бедная руда)';
    ELSE
        RETURN 'Отходы (пустая порода)';
    END IF;
END;
$$;

-- 1.2. Тестирование функции
SELECT classify_ore_quality(67.5) AS test_1;
SELECT classify_ore_quality(52.0) AS test_2;
SELECT classify_ore_quality(15.0) AS test_3;

-- 1.3. Использование функции в запросе
SELECT
    oq.sample_number,
    oq.fe_content,
    classify_ore_quality(oq.fe_content) AS quality_class,
    m.mine_name,
    d.full_date
FROM fact_ore_quality oq
JOIN dim_mine m ON oq.mine_id = m.mine_id
JOIN dim_date d ON oq.date_id = d.date_id
WHERE oq.date_id BETWEEN 20250101 AND 20250131
ORDER BY oq.fe_content DESC
LIMIT 20;

-- =====================================================
-- Часть 2. Табличная функция — отчёт по добыче
-- =====================================================

-- 2.1. Создание функции RETURNS TABLE
CREATE OR REPLACE FUNCTION get_production_report(
    p_date_from INT,
    p_date_to   INT,
    p_mine_id   INT DEFAULT NULL
)
RETURNS TABLE (
    mine_name      VARCHAR,
    shift_name     VARCHAR,
    total_tons     NUMERIC,
    total_trips    BIGINT,
    avg_tons_trip  NUMERIC,
    equipment_cnt  BIGINT
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    RETURN QUERY
    SELECT
        m.mine_name::VARCHAR,
        s.shift_name::VARCHAR,
        ROUND(SUM(fp.tons_mined)::numeric, 2) AS total_tons,
        SUM(fp.trips_count)::BIGINT AS total_trips,
        ROUND(
            (SUM(fp.tons_mined) / NULLIF(SUM(fp.trips_count), 0))::numeric,
            2
        ) AS avg_tons_trip,
        COUNT(DISTINCT fp.equipment_id)::BIGINT AS equipment_cnt
    FROM fact_production fp
    JOIN dim_mine m  ON fp.mine_id = m.mine_id
    JOIN dim_shift s ON fp.shift_id = s.shift_id
    WHERE fp.date_id BETWEEN p_date_from AND p_date_to
      AND (p_mine_id IS NULL OR fp.mine_id = p_mine_id)
    GROUP BY m.mine_name, s.shift_name
    ORDER BY m.mine_name, s.shift_name;
END;
$$;

-- 2.2. Вызов функции
SELECT * FROM get_production_report(20250101, 20250131);

SELECT * FROM get_production_report(20250101, 20250131, 2);

SELECT * FROM get_production_report(
    p_date_from := 20250101,
    p_date_to   := 20250131,
    p_mine_id   := 1
);

-- 2.3. Использование функции в запросе
SELECT
    pr.mine_name,
    pr.shift_name,
    pr.total_tons,
    pr.equipment_cnt,
    ROUND(
        (pr.total_tons / NULLIF(pr.equipment_cnt, 0))::numeric,
        2
    ) AS tons_per_equip
FROM get_production_report(20250101, 20250131) pr
WHERE pr.total_tons > 100
ORDER BY tons_per_equip DESC;

-- =====================================================
-- Часть 3. Процедура с управлением транзакциями
-- =====================================================

-- 3.1. Подготовка staging-таблицы
CREATE TABLE IF NOT EXISTS staging_production (
    LIKE fact_production INCLUDING DEFAULTS
);

INSERT INTO staging_production
SELECT *
FROM fact_production
WHERE date_id = 20250115
LIMIT 10;

-- 3.2. Создание процедуры загрузки
CREATE OR REPLACE PROCEDURE load_daily_production(
    p_date_id INT,
    OUT p_deleted INT,
    OUT p_inserted INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    DELETE FROM staging_production
    WHERE date_id = p_date_id;

    GET DIAGNOSTICS p_deleted = ROW_COUNT;
    RAISE NOTICE 'Удалено из staging: % строк', p_deleted;

    COMMIT;

    INSERT INTO staging_production
    SELECT *
    FROM fact_production
    WHERE date_id = p_date_id;

    GET DIAGNOSTICS p_inserted = ROW_COUNT;
    RAISE NOTICE 'Загружено в staging: % строк', p_inserted;

    COMMIT;
END;
$$;

-- 3.3. Вызов процедуры
CALL load_daily_production(20250115, NULL, NULL);

-- 3.4. Демонстрация: COMMIT в функции запрещён
CREATE OR REPLACE FUNCTION test_commit_in_function()
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO staging_production
    SELECT *
    FROM fact_production
    LIMIT 1;

    COMMIT;
END;
$$;

-- =====================================================
-- Часть 4. Динамический SQL
-- =====================================================

-- 4.1. Базовый EXECUTE
CREATE OR REPLACE FUNCTION count_rows(p_table_name TEXT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_count BIGINT;
BEGIN
    EXECUTE format('SELECT COUNT(*) FROM %I', p_table_name)
    INTO v_count;

    RETURN v_count;
END;
$$;

SELECT count_rows('fact_production') AS fact_production_rows;
SELECT count_rows('dim_mine') AS dim_mine_rows;
SELECT count_rows('fact_equipment_telemetry') AS fact_equipment_telemetry_rows;

-- 4.2. Универсальная группировка
CREATE OR REPLACE FUNCTION production_by_dimension(
    p_dimension VARCHAR,
    p_date_from INT,
    p_date_to   INT
)
RETURNS TABLE (
    dimension_value VARCHAR,
    total_tons NUMERIC,
    avg_trips NUMERIC
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_join  TEXT;
    v_field TEXT;
BEGIN
    CASE p_dimension
        WHEN 'mine' THEN
            v_join  := 'JOIN dim_mine d ON fp.mine_id = d.mine_id';
            v_field := 'd.mine_name';
        WHEN 'shift' THEN
            v_join  := 'JOIN dim_shift d ON fp.shift_id = d.shift_id';
            v_field := 'd.shift_name';
        WHEN 'operator' THEN
            v_join  := 'JOIN dim_operator d ON fp.operator_id = d.operator_id';
            v_field := 'd.last_name || '' '' || d.first_name';
        ELSE
            RAISE EXCEPTION
                'Неизвестное измерение: %. Допустимые: mine, shift, operator',
                p_dimension;
    END CASE;

    RETURN QUERY EXECUTE format(
        'SELECT %s::VARCHAR AS dimension_value,
                ROUND(SUM(fp.tons_mined)::numeric, 2) AS total_tons,
                ROUND(AVG(fp.trips_count)::numeric, 2) AS avg_trips
         FROM fact_production fp
         %s
         WHERE fp.date_id BETWEEN $1 AND $2
         GROUP BY 1
         ORDER BY 2 DESC',
        v_field, v_join
    )
    USING p_date_from, p_date_to;
END;
$$;

SELECT * FROM production_by_dimension('mine', 20250101, 20250131);
SELECT * FROM production_by_dimension('shift', 20250101, 20250131);
SELECT * FROM production_by_dimension('operator', 20250101, 20250131);

-- 4.3. Демонстрация SQL-инъекции (небезопасный пример)
CREATE OR REPLACE FUNCTION unsafe_count(p_table TEXT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_count BIGINT;
BEGIN
    EXECUTE 'SELECT COUNT(*) FROM ' || p_table INTO v_count;
    RETURN v_count;
END;
$$;

SELECT unsafe_count('dim_mine') AS unsafe_demo_ok;