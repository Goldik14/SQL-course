--Задание 1. Анализ длины строковых полей
SELECT
    equipment_name,
    LENGTH(equipment_name) AS name_len,
    LENGTH(inventory_number) AS inv_len,
    LENGTH(model) AS model_len,
    LENGTH(manufacturer) AS manuf_len,
    LENGTH(equipment_name) + LENGTH(inventory_number) + LENGTH(model) + LENGTH(manufacturer) AS total_text_length
FROM dim_equipment
ORDER BY total_text_length DESC, equipment_name;
--Задание 2. Разбор инвентарного номера
SELECT 
    inventory_number,
    SPLIT_PART(inventory_number, '-', 1) AS prefix,
    SPLIT_PART(inventory_number, '-', 2) AS type_code,
    CAST(SPLIT_PART(inventory_number, '-', 3) AS INTEGER) AS serial_number,
    CASE SPLIT_PART(inventory_number, '-', 2)
        WHEN 'LHD' THEN 'Погрузочно-доставочная машина'
        WHEN 'TRUCK' THEN 'Шахтный самосвал'
        WHEN 'CART' THEN 'Вагонетка'
        WHEN 'SKIP' THEN 'Скиповой подъёмник'
        ELSE 'Неизвестно'
    END AS type_description
FROM dim_equipment
ORDER BY type_code, serial_number;
--Задание 3. Краткое имя оператора
SELECT 
    last_name,
    COALESCE(first_name || ' ' || SUBSTRING(middle_name,1,1) || '.', first_name) AS short_name,
    COALESCE(SUBSTRING(first_name,1,1) || '.' || COALESCE(SUBSTRING(middle_name,1,1) || '.', '' ) || ' ' || last_name, last_name) AS initials_first,
    UPPER(last_name) AS last_name_upper,
    LOWER(position) AS position_lower
FROM dim_operator
ORDER BY last_name;
--Задание 4. Поиск оборудования по шаблону
-- 1. Название с "ПДМ"
SELECT * FROM dim_equipment
WHERE equipment_name LIKE '%ПДМ%';

-- 2. Производитель, начинающийся на "S" (игнор регистра)
SELECT * FROM dim_equipment
WHERE manufacturer ILIKE 'S%';

-- 3. Шахты с кавычками в названии
SELECT * FROM dim_mine
WHERE mine_name LIKE '%"%';

-- 4. Инвентарные номера с серийной частью 001–010
SELECT * FROM dim_equipment
WHERE SPLIT_PART(inventory_number, '-', 3) ~ '^(00[1-9]|010)$';

--Задание 5. Список оборудования по шахтам
SELECT 
    m.mine_name,
    COUNT(e.equipment_id) AS equipment_count,
    STRING_AGG(e.equipment_name, ', ' ORDER BY e.equipment_name) AS equipment_list,
    STRING_AGG(DISTINCT e.manufacturer, ', ' ORDER BY e.manufacturer) AS manufacturers
FROM dim_mine m
JOIN dim_equipment e ON e.mine_id = m.mine_id
GROUP BY m.mine_name
ORDER BY m.mine_name;

--Задание 6. Возраст оборудования
SELECT 
    equipment_name,
    commissioning_date,
    AGE(CURRENT_DATE, commissioning_date) AS age_full,
    EXTRACT(YEAR FROM AGE(CURRENT_DATE, commissioning_date)) AS age_years,
    CURRENT_DATE - commissioning_date AS days_in_service,
    CASE 
        WHEN EXTRACT(YEAR FROM AGE(CURRENT_DATE, commissioning_date)) < 2 THEN 'Новое'
        WHEN EXTRACT(YEAR FROM AGE(CURRENT_DATE, commissioning_date)) BETWEEN 2 AND 4 THEN 'Рабочее'
        ELSE 'Требует внимания'
    END AS category
FROM dim_equipment
ORDER BY age_years DESC;

--Задание 7. Форматирование дат
SELECT
    equipment_name,
    TO_CHAR(commissioning_date, 'DD.MM.YYYY') AS russian_format,
    TO_CHAR(commissioning_date, 'DD Month YYYY "г."') AS full_format,
    TO_CHAR(commissioning_date, 'YYYY-MM-DD') AS iso_format,
    TO_CHAR(commissioning_date, 'YYYY-"Q"Q') AS year_quarter,
    TO_CHAR(commissioning_date, 'Day') AS weekday,
    TO_CHAR(commissioning_date, 'YYYY-MM') AS year_month
FROM dim_equipment;

--Задание 8. Анализ простоев
-- По дням недели
SELECT 
    EXTRACT(DOW FROM start_time) AS day_of_week,
    COUNT(*) AS downtime_count,
    AVG(duration_min) AS avg_duration
FROM fact_equipment_downtime
GROUP BY day_of_week
ORDER BY day_of_week;

-- По часам
SELECT 
    EXTRACT(HOUR FROM start_time) AS hour_of_day,
    COUNT(*) AS downtime_count
FROM fact_equipment_downtime
GROUP BY hour_of_day
ORDER BY downtime_count DESC
LIMIT 1;  -- пиковый час

--Задание 9. Калибровка датчиков
SELECT
    s.sensor_code,
    e.equipment_name,
    s.sensor_type_id,
    CURRENT_DATE - s.calibration_date AS days_since_calibration,
    s.calibration_date + INTERVAL '180 days' AS next_calibration,
    CASE
        WHEN CURRENT_DATE - s.calibration_date > 180 THEN 'Просрочена'
        WHEN CURRENT_DATE - s.calibration_date BETWEEN 150 AND 180 THEN 'Скоро'
        ELSE 'В норме'
    END AS status
FROM dim_sensor s
JOIN dim_equipment e ON e.equipment_id = s.equipment_id
ORDER BY status DESC, s.calibration_date;

--Задание 10. Комплексный отчёт
SELECT
    '[' || et.type_name || '] ' || e.equipment_name || ' (' || e.manufacturer || ' ' || e.model || ')' ||
    ' | Шахта: ' || m.mine_name ||
    ' | Введён: ' || TO_CHAR(e.commissioning_date, 'DD.MM.YYYY') ||
    ' | Возраст: ' || EXTRACT(YEAR FROM AGE(CURRENT_DATE, e.commissioning_date)) || ' лет' ||
    ' | Статус: ' || UPPER(
        CASE e.status
            WHEN 'active' THEN 'АКТИВЕН'
            WHEN 'maintenance' THEN 'НА ТО'
            WHEN 'decommissioned' THEN 'СПИСАН'
        END
    ) ||
    ' | Видеорег.: ' || CASE WHEN e.has_video_recorder = TRUE THEN 'ДА' ELSE 'НЕТ' END ||
    ' | Навигация: ' || CASE WHEN e.has_navigation = TRUE THEN 'ДА' ELSE 'НЕТ' END AS equipment_card
FROM dim_equipment e
JOIN dim_equipment_type et ON et.equipment_type_id = e.equipment_id
JOIN dim_mine m ON m.mine_id = e.mine_id;