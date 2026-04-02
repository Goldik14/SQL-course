--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- МОДУЛЬ 5. DML (INSERT / UPDATE / DELETE)
-- База: Руда+
-- =========================================

-- =========================================
-- ЧАСТЬ 1. INSERT
-- =========================================

-- 1.1 Вставка одной строки
INSERT INTO practice_dim_equipment (
    equipment_id, equipment_type_id, mine_id,
    equipment_name, inventory_number,
    manufacturer, model, year_manufactured,
    commissioning_date, status,
    has_video_recorder, has_navigation
)
VALUES (
    100, 1, 1,
    'ПДМ-20 «Титан»', 'INV-LHD-020',
    'Atlas Copco', 'Scooptram ST18', 2025,
    '2025-03-01', 'active',
    TRUE, TRUE
);

-- Проверка
SELECT equipment_id, equipment_name, inventory_number, status
FROM practice_dim_equipment
WHERE equipment_id = 100;


-- 1.2 Вставка нескольких строк
INSERT INTO practice_dim_downtime_reason (
    reason_id, reason_name, reason_code, category, description
)
VALUES
    (100, 'Замена конвейерной ленты', 'CONV_BELT', 'плановый',
     'Плановая замена изношенной конвейерной ленты'),
    (101, 'Обрыв тягового каната', 'ROPE_BREAK', 'внеплановый',
     'Аварийный обрыв тягового каната'),
    (102, 'Калибровка навигации', 'NAV_CALIB', 'плановый',
     'Калибровка навигационной системы');

-- Проверка
SELECT reason_id, reason_name, reason_code, category
FROM practice_dim_downtime_reason
WHERE reason_id >= 100
ORDER BY reason_id;


-- 1.3 INSERT ... SELECT
INSERT INTO practice_fact_production (
    production_id, date_id, shift_id, mine_id, shaft_id,
    equipment_id, operator_id, location_id, ore_grade_id,
    tons_mined, tons_transported, trips_count,
    distance_km, fuel_consumed_l, operating_hours
)
SELECT
    (SELECT COALESCE(MAX(production_id),0) FROM practice_fact_production)
    + ROW_NUMBER() OVER (),
    date_id, shift_id, mine_id, shaft_id,
    equipment_id, operator_id, location_id, ore_grade_id,
    tons_mined, tons_transported, trips_count,
    distance_km, fuel_consumed_l, operating_hours
FROM staging_production
WHERE is_validated = TRUE;

-- Проверка
SELECT COUNT(*) AS total,
       COUNT(*) FILTER (WHERE production_id >= 1000) AS from_staging
FROM practice_fact_production;


-- 1.4 INSERT ... RETURNING
INSERT INTO practice_dim_operator (
    operator_id, tab_number, last_name, first_name, middle_name,
    position, qualification, hire_date, mine_id
)
VALUES (
    100, 'TAB-042', 'Козлов', 'Андрей', 'Петрович',
    'Машинист ПДМ', '5 разряд', '2025-01-15', 1
)
RETURNING operator_id, tab_number,
          last_name || ' ' || first_name AS full_name;


-- =========================================
-- ЧАСТЬ 2. UPDATE
-- =========================================

-- 2.1 Базовый UPDATE
UPDATE practice_dim_equipment
SET status = 'maintenance'
WHERE equipment_id = 5;

-- Проверка
SELECT equipment_id, equipment_name, status
FROM practice_dim_equipment
WHERE equipment_id = 5;


-- 2.2 UPDATE нескольких колонок
UPDATE practice_dim_equipment
SET has_navigation = TRUE,
    has_video_recorder = TRUE
WHERE equipment_id IN (4, 5, 6);

-- Проверка
SELECT equipment_id, equipment_name,
       has_navigation, has_video_recorder
FROM practice_dim_equipment
WHERE equipment_id IN (4, 5, 6);


-- 2.3 UPDATE с подзапросом
UPDATE practice_dim_equipment
SET status = 'maintenance'
WHERE equipment_id IN (
    SELECT DISTINCT equipment_id
    FROM practice_fact_downtime
    WHERE is_planned = FALSE
      AND duration_min > 120
)
AND status = 'active';


-- 2.4 UPDATE ... FROM
UPDATE practice_dim_equipment e
SET status = s.new_status
FROM staging_equipment_status s
WHERE e.inventory_number = s.inventory_number
  AND s.new_status IS NOT NULL
  AND e.status IS DISTINCT FROM s.new_status;


-- 2.5 UPDATE ... RETURNING
UPDATE practice_dim_equipment
SET status = 'active'
WHERE status = 'maintenance'
RETURNING equipment_id, equipment_name,
          'maintenance → active' AS change_description;


-- =========================================
-- ЧАСТЬ 3. DELETE
-- =========================================

-- 3.1 DELETE
DELETE FROM practice_fact_telemetry
WHERE quality_flag = 'ERROR';


-- 3.2 DELETE с подзапросом
DELETE FROM practice_fact_production
WHERE date_id IN (
    SELECT date_id
    FROM dim_date
    WHERE is_weekend = TRUE
      AND year = 2024
      AND month = 3
);


-- 3.3 DELETE + архив (CTE)
WITH deleted AS (
    DELETE FROM practice_fact_telemetry
    WHERE is_alarm = TRUE
    RETURNING *
)
INSERT INTO practice_archive_telemetry (
    telemetry_id, date_id, time_id, equipment_id,
    sensor_id, location_id, sensor_value,
    is_alarm, quality_flag, loaded_at
)
SELECT * FROM deleted;

-- Проверка
SELECT * FROM practice_archive_telemetry;


-- 3.4 TRUNCATE
TRUNCATE TABLE staging_telemetry RESTART IDENTITY;


-- =========================================
-- ЧАСТЬ 4. MERGE / UPSERT
-- =========================================

-- 4.1 MERGE
MERGE INTO practice_dim_downtime_reason AS target
USING staging_downtime_reasons AS source
ON target.reason_code = source.reason_code

WHEN MATCHED THEN
    UPDATE SET
        reason_name = source.reason_name,
        category = source.category,
        description = source.description

WHEN NOT MATCHED THEN
    INSERT (reason_id, reason_name, reason_code, category, description)
    VALUES (
        (SELECT COALESCE(MAX(reason_id), 0) + 1
         FROM practice_dim_downtime_reason),
        source.reason_name,
        source.reason_code,
        source.category,
        source.description
    );


-- 4.2 ON CONFLICT DO NOTHING
INSERT INTO practice_dim_operator (
    operator_id, tab_number, last_name, first_name,
    position, qualification, hire_date, mine_id
)
VALUES (101, 'TAB-099', 'Новиков', 'Пётр',
        'Водитель самосвала', '4 разряд', '2025-02-01', 2)
ON CONFLICT (tab_number) DO NOTHING;


-- 4.3 ON CONFLICT DO UPDATE
INSERT INTO practice_dim_ore_grade (
    ore_grade_id, grade_name, grade_code,
    fe_content_min, fe_content_max, description
)
VALUES
    (100, 'Премиум-2025', 'PREM', 66.00, 73.00,
     'Обновлённый стандарт качества'),
    (200, 'Ультра', 'ULTR', 72.00, 80.00,
     'Руда ультравысокого качества')
ON CONFLICT (grade_code) DO UPDATE SET
    grade_name     = EXCLUDED.grade_name,
    fe_content_min = EXCLUDED.fe_content_min,
    fe_content_max = EXCLUDED.fe_content_max,
    description    = EXCLUDED.description;


-- =========================================
-- ЧАСТЬ 5. ТРАНЗАКЦИИ
-- =========================================

BEGIN;

UPDATE practice_dim_equipment
SET status = 'decommissioned'
WHERE equipment_id = 1;

-- Проверка внутри транзакции
SELECT equipment_id, equipment_name, status
FROM practice_dim_equipment
WHERE equipment_id = 1;

-- Откат
ROLLBACK;

-- Проверка после отката
SELECT equipment_id, equipment_name, status
FROM practice_dim_equipment
WHERE equipment_id = 1;