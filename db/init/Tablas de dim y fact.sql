Tablas de dim y fact
-- TABLAS DE DIMENSIONES
-- Dimension Socios
CREATE TABLE dim_members AS
SELECT 
    id AS member_key,
    TRIM(full_name) AS full_name,
    COALESCE(LOWER(TRIM(email)), 'No email registered') AS email,
    CAST(join_date AS DATE) AS join_date,
    COALESCE(is_active, FALSE) AS is_active,
    CASE 
        WHEN join_date IS NULL THEN 'No date'
        WHEN CAST(join_date AS DATE) < '2023-07-01' THEN 'Old'
        ELSE 'Recent'
    END AS cohort_segment
FROM members;

SELECT * FROM dim_members;

-- Dimension Items del Catalogo
CREATE TABLE dim_catalogue_items AS
SELECT 
    id AS item_key,
    TRIM(title) AS title,
    COALESCE(TRIM(author), 'Unknown author') AS author,
    LOWER(TRIM(item_type)) AS item_type, -- book, dvd, magazine
    COALESCE(CAST(available_copies AS INT), 0) AS available_copies
FROM catalogue_items;

SELECT * FROM dim_catalogue_items;

-- Dimension Calendario (Generada a partir del rango de fechas de operacion)
CREATE TABLE dim_date AS
WITH date_series AS (
    SELECT generate_series(
        DATE '2023-01-01', 
        CURRENT_DATE, 
        INTERVAL '1 day'
    )::DATE AS date_key
)
SELECT 
    date_key,
    EXTRACT(YEAR FROM date_key) AS year,
    EXTRACT(MONTH FROM date_key) AS month,
    TO_CHAR(date_key, 'YYYY-MM') AS year_month,
    EXTRACT(DOW FROM date_key) AS day_of_week
FROM date_series;

SELECT * FROM dim_date;

-- TABLAS DE HECHOS
-- Hechos de Prestamos
CREATE TABLE fact_loans AS
SELECT 
    id AS loan_key,
    member_id AS member_key,
    item_id AS item_key,
    CAST(loan_date AS DATE) AS loan_date_key,
    CAST(due_date AS DATE) AS due_date_key,
    CAST(return_date AS DATE) AS return_date_key,
    -- Metricas calculadas de negocio:
    (CAST(due_date AS DATE) - CAST(loan_date AS DATE)) AS allowed_days,
    CASE 
        WHEN return_date IS NOT NULL THEN (CAST(return_date AS DATE) - CAST(loan_date AS DATE))
        ELSE (CURRENT_DATE - CAST(loan_date AS DATE))
    END AS actual_days_held,
    CASE 
        WHEN return_date IS NULL THEN 'Ongoing'
        ELSE 'Returned'
    END AS loan_status,
    -- Flag y días de retraso (morosidad)
    CASE 
        WHEN return_date IS NOT NULL AND CAST(return_date AS DATE) > CAST(due_date AS DATE) THEN 1
        WHEN return_date IS NULL AND CURRENT_DATE > CAST(due_date AS DATE) THEN 1
        ELSE 0
    END AS is_overdue,
    GREATEST(0, COALESCE(CAST(return_date AS DATE), CURRENT_DATE) - CAST(due_date AS DATE)) AS overdue_days
FROM loans;

SELECT * FROM fact_loans;

-- Hechos de Reservas
CREATE TABLE fact_holds AS
SELECT 
    id AS hold_key,
    member_id AS member_key,
    item_id AS item_key,
    CAST(placed_date AS DATE) AS placed_date_key,
    LOWER(TRIM(status)) AS hold_status, -- active, fulfilled, canceled
    CASE WHEN LOWER(TRIM(status)) = 'fulfilled' THEN 1 ELSE 0 END AS is_fulfilled,
    CASE WHEN LOWER(TRIM(status)) = 'canceled' THEN 1 ELSE 0 END AS is_canceled,
    CASE WHEN LOWER(TRIM(status)) = 'active' THEN 1 ELSE 0 END AS is_active_hold
FROM holds;

SELECT * FROM fact_holds;
