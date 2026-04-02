--schema ushakov

SET search_path TO ushakov, public;

--Часть 1. Планы выполнения запросов

--1.1 EXPLAIN
EXPLAIN
SELECT * FROM fact_production
WHERE date_id = 20240315;

--1.2 EXPLAIN ANALYZE
EXPLAIN
SELECT * FROM fact_production
WHERE date_id = 20240315;

--1.3 EXPLAIN ANALYZE + BUFFERS
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM fact_production
WHERE date_id = 20240315;

--1.4 EXPLAIN ANALYZE + BUFFERS
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM fact_production
WHERE date_id = 20240315;

--1.5 EXPLAIN FORMAT JSON
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
SELECT fp.equipment_id,
       de.equipment_name,
       SUM(fp.tons_mined) AS total_tons
FROM fact_production fp
JOIN dim_equipment de ON fp.equipment_id = de.equipment_id
WHERE fp.date_id BETWEEN 20240301 AND 20240331
GROUP BY fp.equipment_id, de.equipment_name
ORDER BY total_tons DESC;

--1.6. План сложного аналитического запроса
EXPLAIN (ANALYZE, BUFFERS)
SELECT dd.month_name,
       dm.mine_name,
       COUNT(*) AS downtimes,
       SUM(fd.duration_min) AS total_downtime_min
FROM fact_equipment_downtime fd
JOIN dim_date dd ON fd.date_id = dd.date_id
JOIN dim_mine dm ON fd.equipment_id IN (
    SELECT equipment_id FROM dim_equipment WHERE mine_id = dm.mine_id
)
WHERE dd.year = 2024
GROUP BY dd.month_name, dm.mine_name
ORDER BY total_downtime_min DESC;

--Часть 2. Sequential Scan vs Index Scan

--2.1. Запрос без подходящего индекса
EXPLAIN ANALYZE
SELECT equipment_id, date_id, fuel_consumed_l
FROM fact_production
WHERE fuel_consumed_l > 50;

--2.2. Создаём индекс и сравниваем
-- Создаём B-tree индекс
CREATE INDEX idx_prod_fuel ON fact_production(fuel_consumed_l);

-- Повторяем тот же запрос
EXPLAIN ANALYZE
SELECT equipment_id, date_id, fuel_consumed_l
FROM fact_production
WHERE fuel_consumed_l > 50;

--2.3. Убираем индекс
DROP INDEX idx_prod_fuel;

--Часть 3. Избирательность и статистика

--3.1. Просмотр статистики столбца
SELECT attname,
       null_frac,
       n_distinct,
       most_common_vals,
       most_common_freqs,
       correlation
FROM pg_stats
WHERE tablename = 'fact_production'
  AND attname = 'equipment_id';

--3.2. Расчёт избирательности вручную
-- Сколько всего строк в таблице?
SELECT COUNT(*) AS total_rows FROM fact_production;

-- Сколько строк с equipment_id = 5?
SELECT COUNT(*) AS matching_rows
FROM fact_production
WHERE equipment_id = 5;

--3.3. Сравнение столбцов с разной избирательностью
-- Статистика по нескольким столбцам
SELECT attname, n_distinct,
       CASE
           WHEN n_distinct > 0 THEN ROUND(1.0 / n_distinct, 4)
           ELSE ROUND(-1.0 / n_distinct, 4)
       END AS approx_selectivity
FROM pg_stats
WHERE tablename = 'fact_production'
  AND attname IN ('equipment_id', 'date_id', 'shift_id', 'mine_id')
ORDER BY n_distinct DESC;

--Часть 4. Просмотр существующих индексов

--4.1. Системный каталог pg_indexes
-- Все индексы таблицы fact_production
SELECT indexname, indexdef
FROM pg_indexes
WHERE tablename = 'fact_production'
ORDER BY indexname;

--4.2. Размеры индексов и статистика использования
SELECT indexrelname AS index_name,
       pg_size_pretty(pg_relation_size(indexrelid)) AS index_size,
       idx_scan AS times_used,
       idx_tup_read AS tuples_read
FROM pg_stat_user_indexes
WHERE relname = 'fact_production'
ORDER BY pg_relation_size(indexrelid) DESC;

--4.3. Соотношение размеров: таблица vs индексы
SELECT pg_size_pretty(pg_table_size('fact_production')) AS table_size,
       pg_size_pretty(pg_indexes_size('fact_production')) AS indexes_size,
       pg_size_pretty(pg_total_relation_size('fact_production')) AS total_size,
       ROUND(100.0 * pg_indexes_size('fact_production') /
             NULLIF(pg_total_relation_size('fact_production'), 0), 1) AS indexes_pct
FROM pg_class
WHERE relname = 'fact_production';

--Часть 5. Создание различных типов индексов

--5.1. Частичный индекс 
-- Частичный индекс: только аварийные показания
CREATE INDEX idx_telemetry_alarm
ON fact_equipment_telemetry(date_id, equipment_id)
WHERE is_alarm = TRUE;

-- Запрос 1: с условием is_alarm = TRUE (индекс используется)
EXPLAIN ANALYZE
SELECT * FROM fact_equipment_telemetry
WHERE date_id = 20240315
  AND equipment_id = 3
  AND is_alarm = TRUE;

-- Запрос 2: БЕЗ условия is_alarm (индекс НЕ используется)
EXPLAIN ANALYZE
SELECT * FROM fact_equipment_telemetry
WHERE date_id = 20240315
  AND equipment_id = 3;

--5.2. Индекс по выражению
-- Индекс по выражению: год-месяц из date_id
CREATE INDEX idx_prod_year_month
ON fact_production ((date_id / 100));

-- Запрос 1: выражение совпадает — индекс используется
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE date_id / 100 = 202403;

-- Запрос 2: выражение другое — индекс НЕ используется
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE date_id BETWEEN 20240301 AND 20240399;

--5.3. Покрывающий индекс
-- Покрывающий индекс: ключ date_id + дополнительные столбцы в INCLUDE
CREATE INDEX idx_prod_date_covering
ON fact_production(date_id)
INCLUDE (equipment_id, tons_mined);

-- Запрос 1: все столбцы есть в индексе — Index Only Scan
EXPLAIN ANALYZE
SELECT date_id, equipment_id, tons_mined
FROM fact_production
WHERE date_id = 20240315;

-- Запрос 2: нужен дополнительный столбец — уже НЕ Index Only Scan
EXPLAIN ANALYZE
SELECT date_id, equipment_id, tons_mined, fuel_consumed_l
FROM fact_production
WHERE date_id = 20240315;

--Часть 6. Композитные индексы и порядок столбцов

--6.1. Создание и тестирование композитного индекса
-- Композитный индекс: equipment_id + date_id
CREATE INDEX idx_prod_equip_date
ON fact_production(equipment_id, date_id);

--тест
-- Запрос 1: оба столбца (оптимально)
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE equipment_id = 5
  AND date_id BETWEEN 20240301 AND 20240331;

-- Запрос 2: только ведущий столбец (работает)
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE equipment_id = 5;

-- Запрос 3: только второй столбец (индекс НЕ используется)
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE date_id = 20240315;

--6.2. Обратный порядок столбцов — эксперимент
-- Создаём индекс с обратным порядком
CREATE INDEX idx_prod_date_equip
ON fact_production(date_id, equipment_id);

-- Тот же запрос — какой индекс выберет PostgreSQL?
EXPLAIN ANALYZE
SELECT * FROM fact_production
WHERE equipment_id = 5
  AND date_id BETWEEN 20240301 AND 20240331;

--Часть 7. Команда CLUSTER

--7.1. Физический порядок строк до CLUSTER
-- Смотрим текущий физический порядок (ctid = физический адрес строки)
SELECT ctid, date_id, equipment_id, tons_mined
FROM fact_production
ORDER BY ctid
LIMIT 20;

--7.2. Проверяем корреляцию до CLUSTER
SELECT attname, correlation
FROM pg_stats
WHERE tablename = 'fact_production'
  AND attname = 'date_id';

--7.3. Применяем CLUSTER
-- Кластеризуем таблицу по индексу на date_id
-- ВНИМАНИЕ: CLUSTER блокирует таблицу на время выполнения!
CLUSTER fact_production USING idx_fact_production_date;

-- Обновляем статистику
ANALYZE fact_production;

--7.4. Проверяем результат
-- Физический порядок после CLUSTER
SELECT ctid, date_id, equipment_id, tons_mined
FROM fact_production
ORDER BY ctid
LIMIT 20;

-- Проверяем корреляцию
SELECT attname, correlation
FROM pg_stats
WHERE tablename = 'fact_production'
  AND attname = 'date_id';