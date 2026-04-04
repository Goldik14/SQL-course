--schema ushakov

SET search_path TO ushakov, public;

-- =========================================
-- Практическая работа — Модуль 18
-- =========================================

-- =====================================================
-- Часть 1. BEGIN / COMMIT / ROLLBACK
-- =====================================================

-- -----------------------------
-- Шаг 1.1. Успешная транзакция
-- -----------------------------

-- СЕССИЯ A
BEGIN;

INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800001,
    20250301,
    1,
    1,
    1,
    1,
    120.5,
    10,
    7.5
);

SELECT *
FROM fact_production
WHERE production_id = 800001;

-- СЕССИЯ B
SELECT *
FROM fact_production
WHERE production_id = 800001;

-- СЕССИЯ A
COMMIT;

-- СЕССИЯ B
SELECT *
FROM fact_production
WHERE production_id = 800001;

-- -----------------------------
-- Шаг 1.2. Откат транзакции
-- -----------------------------

-- СЕССИЯ A
BEGIN;

INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800002,
    20250301,
    2,
    2,
    1,
    2,
    300.0,
    20,
    8.0
);

ROLLBACK;

SELECT *
FROM fact_production
WHERE production_id = 800002;

-- -----------------------------
-- Шаг 1.3. Ошибка внутри транзакции
-- -----------------------------

BEGIN;

INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800003,
    20250301,
    1,
    1,
    1,
    1,
    100.0,
    8,
    7.0
);

-- Ожидаемая ошибка FK
INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800004,
    20250301,
    1,
    99999,
    1,
    1,
    50.0,
    4,
    3.0
);

-- После ошибки транзакция испорчена
SELECT 1;

ROLLBACK;

-- =====================================================
-- Часть 2. SAVEPOINT
-- =====================================================

BEGIN;

INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800010,
    20250302,
    1,
    1,
    1,
    1,
    110.0,
    9,
    7.0
);

SAVEPOINT sp_quality;

INSERT INTO fact_ore_quality (
    quality_id,
    date_id,
    shift_id,
    mine_id,
    sample_number,
    fe_content,
    moisture_percent
)
VALUES (
    900001,
    20250302,
    1,
    1,
    'ORE-2025-0001',
    55.5,
    3.2
);

SAVEPOINT sp_quality_2;

-- Ожидаемая ошибка: duplicate key
INSERT INTO fact_ore_quality (
    quality_id,
    date_id,
    shift_id,
    mine_id,
    sample_number,
    fe_content,
    moisture_percent
)
VALUES (
    900001,
    20250302,
    1,
    1,
    'ORE-2025-0002',
    52.0,
    3.8
);

ROLLBACK TO sp_quality_2;

SELECT *
FROM fact_ore_quality
WHERE quality_id = 900001;

COMMIT;

SELECT *
FROM fact_production
WHERE production_id = 800010;

SELECT *
FROM fact_ore_quality
WHERE quality_id = 900001;

-- =====================================================
-- Часть 3. Уровни изоляции
-- =====================================================

-- -----------------------------------------
-- Шаг 3.1. READ COMMITTED — non-repeatable read
-- -----------------------------------------

-- СЕССИЯ A
BEGIN;

SELECT SUM(tons_mined) AS total
FROM fact_production
WHERE date_id = 20250115
  AND mine_id = 1;

-- СЕССИЯ B
INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800020,
    20250115,
    3,
    1,
    1,
    1,
    50.0,
    4,
    3.0
);

-- СЕССИЯ A
SELECT SUM(tons_mined) AS total
FROM fact_production
WHERE date_id = 20250115
  AND mine_id = 1;

COMMIT;

-- -----------------------------------------
-- Шаг 3.2. REPEATABLE READ — стабильный снимок
-- -----------------------------------------

-- СЕССИЯ A
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

SELECT SUM(tons_mined) AS total
FROM fact_production
WHERE date_id = 20250115
  AND mine_id = 1;

-- СЕССИЯ B
INSERT INTO fact_production (
    production_id,
    date_id,
    shift_id,
    equipment_id,
    mine_id,
    operator_id,
    tons_mined,
    trips_count,
    operating_hours
)
VALUES (
    800021,
    20250115,
    3,
    2,
    1,
    2,
    75.0,
    6,
    5.0
);

-- СЕССИЯ A
SELECT SUM(tons_mined) AS total
FROM fact_production
WHERE date_id = 20250115
  AND mine_id = 1;

COMMIT;

-- -----------------------------------------
-- Шаг 3.3. REPEATABLE READ — конфликт обновления
-- -----------------------------------------

-- СЕССИЯ A
BEGIN;
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;

SELECT tons_mined
FROM fact_production
WHERE production_id = 800020;

-- СЕССИЯ B
UPDATE fact_production
SET tons_mined = 999
WHERE production_id = 800020;

-- СЕССИЯ A
UPDATE fact_production
SET tons_mined = 888
WHERE production_id = 800020;

ROLLBACK;

-- =====================================================
-- Часть 4. Блокировки и deadlock
-- =====================================================

-- -----------------------------------------
-- Шаг 4.1. Наблюдение за блокировками
-- -----------------------------------------

-- СЕССИЯ A
BEGIN;

UPDATE fact_production
SET tons_mined = tons_mined + 1
WHERE production_id = 800001;

-- СЕССИЯ B
SELECT
    l.locktype,
    l.relation::regclass AS table_name,
    l.mode,
    l.granted,
    a.pid,
    LEFT(a.query, 60) AS query
FROM pg_locks l
JOIN pg_stat_activity a
    ON l.pid = a.pid
WHERE l.relation IS NOT NULL
  AND a.state <> 'idle'
ORDER BY l.relation, a.pid;

UPDATE fact_production
SET tons_mined = tons_mined + 2
WHERE production_id = 800001;

-- СЕССИЯ A
COMMIT;

-- -----------------------------------------
-- Шаг 4.2. Создание deadlock
-- -----------------------------------------

-- Подготовка
CREATE TABLE IF NOT EXISTS test_deadlock (
    id INT PRIMARY KEY,
    amount NUMERIC DEFAULT 0
);

INSERT INTO test_deadlock (id, amount)
VALUES (1, 1000), (2, 2000)
ON CONFLICT (id) DO NOTHING;

-- СЕССИЯ A
BEGIN;
UPDATE test_deadlock
SET amount = amount - 100
WHERE id = 1;

-- СЕССИЯ B
BEGIN;
UPDATE test_deadlock
SET amount = amount - 200
WHERE id = 2;

-- СЕССИЯ A
UPDATE test_deadlock
SET amount = amount + 100
WHERE id = 2;

-- СЕССИЯ B
UPDATE test_deadlock
SET amount = amount + 200
WHERE id = 1;

-- После deadlock:
-- одна из транзакций получит ошибку
-- в выжившей сессии:
COMMIT;

-- в отменённой сессии:
ROLLBACK;

-- =====================================================
-- Часть 5. Advisory Locks
-- =====================================================

-- -----------------------------------------
-- Шаг 5.1. Защита от дублирования ETL
-- -----------------------------------------

-- СЕССИЯ A
DO $$
DECLARE
    v_lock_id BIGINT := 20250301;
    v_acquired BOOLEAN;
BEGIN
    v_acquired := pg_try_advisory_lock(v_lock_id);

    IF v_acquired THEN
        RAISE NOTICE 'ETL запущен для даты %', v_lock_id;
        PERFORM pg_sleep(10);
        PERFORM pg_advisory_unlock(v_lock_id);
        RAISE NOTICE 'ETL завершён';
    ELSE
        RAISE NOTICE 'ETL уже выполняется!';
    END IF;
END;
$$;

-- СЕССИЯ B
DO $$
DECLARE
    v_acquired BOOLEAN;
BEGIN
    v_acquired := pg_try_advisory_lock(20250301);

    IF v_acquired THEN
        RAISE NOTICE 'Блокировка захвачена';
        PERFORM pg_advisory_unlock(20250301);
    ELSE
        RAISE NOTICE 'ETL уже выполняется другим процессом!';
    END IF;
END;
$$;