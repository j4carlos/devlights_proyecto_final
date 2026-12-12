CREATE SCHEMA IF NOT EXISTS olap;

-- Limpieza previa para re-ejecuciones limpias
DROP TABLE IF EXISTS olap.fact_holds CASCADE;
DROP TABLE IF EXISTS olap.fact_loans CASCADE;
DROP TABLE IF EXISTS olap.dim_date CASCADE;
DROP TABLE IF EXISTS olap.dim_catalogue_items CASCADE;
DROP TABLE IF EXISTS olap.dim_members CASCADE;

-- Dimensión Socios (P5 y P6: actividad/retención y segmentos por antigüedad)
CREATE TABLE olap.dim_members AS
SELECT
    m.id AS member_key,
    TRIM(m.full_name) AS full_name,
    COALESCE(NULLIF(LOWER(TRIM(m.email)), ''), 'No email registered') AS email,
    m.join_date::DATE AS join_date,
    COALESCE(m.is_active, FALSE) AS is_active,
    CASE
        WHEN m.join_date IS NULL THEN 'No date'
        WHEN m.join_date::DATE < DATE '2023-07-01' THEN 'Old'
        ELSE 'Recent'
    END AS cohort_segment
FROM public.members m;

ALTER TABLE olap.dim_members
    ADD CONSTRAINT pk_dim_members PRIMARY KEY (member_key);

-- Dimensión Ítems del Catálogo (P1 y P2: rotación, presión y tipos de ítem)
CREATE TABLE olap.dim_catalogue_items AS
SELECT
    ci.id AS item_key,
    TRIM(ci.title) AS title,
    COALESCE(NULLIF(TRIM(ci.author), ''), 'Unknown author') AS author,
    LOWER(TRIM(ci.item_type)) AS item_type, -- book, dvd, magazine
    COALESCE(ci.available_copies, 0)::INTEGER AS available_copies
FROM public.catalogue_items ci;

ALTER TABLE olap.dim_catalogue_items
    ADD CONSTRAINT pk_dim_catalogue_items PRIMARY KEY (item_key);

-- Dimensión Calendario (rango dinámico cubriendo altas, préstamos, vencimientos, devoluciones y reservas)
CREATE TABLE olap.dim_date AS
WITH bounds AS (
    SELECT
        LEAST(
            COALESCE((SELECT MIN(join_date) FROM public.members), DATE '2023-01-01'),
            COALESCE((SELECT MIN(loan_date) FROM public.loans), DATE '2023-01-01'),
            COALESCE((SELECT MIN(placed_date) FROM public.holds), DATE '2023-01-01'),
            DATE '2023-01-01'
        )::DATE AS start_date,
        GREATEST(
            COALESCE((SELECT MAX(loan_date) FROM public.loans), CURRENT_DATE),
            COALESCE((SELECT MAX(due_date) FROM public.loans), CURRENT_DATE),
            COALESCE((SELECT MAX(return_date) FROM public.loans), CURRENT_DATE),
            COALESCE((SELECT MAX(placed_date) FROM public.holds), CURRENT_DATE),
            CURRENT_DATE
        )::DATE AS end_date
),
date_series AS (
    SELECT generate_series(start_date, end_date, INTERVAL '1 day')::DATE AS date_key
    FROM bounds
)
SELECT
    date_key,
    EXTRACT(YEAR FROM date_key)::INTEGER AS year,
    EXTRACT(MONTH FROM date_key)::INTEGER AS month,
    TO_CHAR(date_key, 'YYYY-MM') AS year_month,
    EXTRACT(DOW FROM date_key)::INTEGER AS day_of_week
FROM date_series;

ALTER TABLE olap.dim_date
    ADD CONSTRAINT pk_dim_date PRIMARY KEY (date_key);

-- TABLAS DE HECHOS
-- Hechos de Préstamos (P1, P3, P5 y P6: morosidad, retrasos, duración y volumen)
CREATE TABLE olap.fact_loans AS
SELECT
    l.id AS loan_key,
    l.member_id AS member_key,
    l.item_id AS item_key,
    l.loan_date::DATE AS loan_date_key,
    l.due_date::DATE AS due_date_key,
    l.return_date::DATE AS return_date_key,
    -- Metricas calculadas de negocio:
    CASE
        WHEN l.due_date IS NOT NULL AND l.loan_date IS NOT NULL
            THEN (l.due_date::DATE - l.loan_date::DATE)
    END::INTEGER AS allowed_days,
    CASE
        WHEN l.return_date IS NOT NULL
            THEN (l.return_date::DATE - l.loan_date::DATE)
        ELSE (CURRENT_DATE - l.loan_date::DATE)
    END::INTEGER AS actual_days_held,
    CASE
        WHEN l.return_date IS NULL THEN 'Ongoing'
        ELSE 'Returned'
    END AS loan_status,
    -- Flag y días de retraso (morosidad)
    CASE
        WHEN l.return_date IS NOT NULL AND l.due_date IS NOT NULL
             AND l.return_date::DATE > l.due_date::DATE THEN 1
        WHEN l.return_date IS NULL AND l.due_date IS NOT NULL
             AND CURRENT_DATE > l.due_date::DATE THEN 1
        ELSE 0
    END::SMALLINT AS is_overdue,
    GREATEST(
        0,
        COALESCE(l.return_date::DATE, CURRENT_DATE) - COALESCE(l.due_date::DATE, CURRENT_DATE)
    )::INTEGER AS overdue_days
FROM public.loans l;

ALTER TABLE olap.fact_loans
    ADD CONSTRAINT pk_fact_loans PRIMARY KEY (loan_key),
    ADD CONSTRAINT fk_fact_loans_member FOREIGN KEY (member_key)
        REFERENCES olap.dim_members (member_key),
    ADD CONSTRAINT fk_fact_loans_item FOREIGN KEY (item_key)
        REFERENCES olap.dim_catalogue_items (item_key),
    ADD CONSTRAINT fk_fact_loans_loan_date FOREIGN KEY (loan_date_key)
        REFERENCES olap.dim_date (date_key),
    ADD CONSTRAINT fk_fact_loans_due_date FOREIGN KEY (due_date_key)
        REFERENCES olap.dim_date (date_key),
    ADD CONSTRAINT fk_fact_loans_return_date FOREIGN KEY (return_date_key)
        REFERENCES olap.dim_date (date_key);

-- Hechos de Reservas (P1, P2 y P4 presión sobre ítems y estados de holds)
CREATE TABLE olap.fact_holds AS
SELECT
    h.id AS hold_key,
    h.member_id AS member_key,
    h.item_id AS item_key,
    h.placed_date::DATE AS placed_date_key,
    LOWER(TRIM(h.status)) AS hold_status, -- active, fulfilled, canceled
    CASE WHEN LOWER(TRIM(h.status)) = 'fulfilled' THEN 1 ELSE 0 END::SMALLINT AS is_fulfilled,
    CASE WHEN LOWER(TRIM(h.status)) = 'canceled' THEN 1 ELSE 0 END::SMALLINT AS is_canceled,
    CASE WHEN LOWER(TRIM(h.status)) = 'active' THEN 1 ELSE 0 END::SMALLINT AS is_active_hold
FROM public.holds h;

ALTER TABLE olap.fact_holds
    ADD CONSTRAINT pk_fact_holds PRIMARY KEY (hold_key),
    ADD CONSTRAINT fk_fact_holds_member FOREIGN KEY (member_key)
        REFERENCES olap.dim_members (member_key),
    ADD CONSTRAINT fk_fact_holds_item FOREIGN KEY (item_key)
        REFERENCES olap.dim_catalogue_items (item_key),
    ADD CONSTRAINT fk_fact_holds_placed_date FOREIGN KEY (placed_date_key)
        REFERENCES olap.dim_date (date_key);