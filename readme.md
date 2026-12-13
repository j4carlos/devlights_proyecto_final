# Dashboard de Biblioteca — Metabase

## 1. Objetivo

El dashboard permite analizar la actividad de la biblioteca, los préstamos, las reservas, la utilización del catálogo y el comportamiento de los socios mediante el modelo dimensional OLAP. Se organiza en tres pestañas: KPIs, Ranking y Segmentación.

## 2. Alcance y convenciones

Las consultas se ejecutan en PostgreSQL desde Metabase. Los campos `member_key`, `loan_key`, `is_overdue` y `cohort_segment` fueron utilizados en las consultas de trabajo. Los resultados corresponden a la captura analizada, no a una actualización en vivo.

**Estado de las consultas:** las consultas de ranking de socios, segmentación y validación reproducen la lógica trabajada. Las consultas propuestas para otros indicadores deben contrastarse con las preguntas guardadas en Metabase. No se pudo acceder al repositorio para recuperar las consultas originales de los compañeros. Los marcadores `<...>` identifican columnas o tablas pendientes de confirmar y deben reemplazarse antes de ejecutar el SQL.

## 3. Pestaña KPIs

### 3.1. Total de préstamos (indicador adicional sugerido)
Cantidad de registros de préstamos. Visualización: Número. Resultado esperado: 3.300.

```sql
SELECT COUNT(*) AS total_prestamos FROM olap.fact_loans;
```

### 3.2. Préstamos promedio por socio
Mide la cantidad de préstamos por socio registrado, incluyendo socios sin movimiento. Visualización: Número. Resultado: 33.

```sql
SELECT ROUND((SELECT COUNT(*) FROM olap.fact_loans)::numeric /
    NULLIF((SELECT COUNT(*) FROM olap.dim_members), 0), 2) AS promedio_prestamos;
```

### 3.3. Préstamos sin devolver
Cantidad y proporción de préstamos sin fecha de devolución. Visualización: Número. Resultado: 441 (13,4%). Consulta equivalente validable sobre OLTP; adaptar a OLAP si se confirma su campo de devolución.

```sql
SELECT COUNT(*) FILTER (WHERE return_date IS NULL) AS sin_devolver,
       ROUND(100.0 * COUNT(*) FILTER (WHERE return_date IS NULL) /
             NULLIF(COUNT(*), 0), 2) AS porcentaje
FROM public.loans;
```

### 3.4. Promedio de días de retraso
Mide los días de demora de préstamos devueltos tarde. Visualización: Número. Resultado mostrado: 16 días. La definición exacta del KPI original debe confirmarse: el promedio neto de todos los devueltos fue 15,66 días, que no es necesariamente igual al promedio exclusivo de devoluciones tardías.

```sql
SELECT ROUND(AVG(return_date - due_date), 2) AS promedio_dias_retraso
FROM public.loans
WHERE return_date > due_date;
```

### 3.5. Tasa de préstamos con retraso (morosidad)
Porcentaje de préstamos devueltos tarde o pendientes vencidos según `is_overdue`. Visualización: Número, sufijo %. Resultado: 98,18%. No equivale exclusivamente a la deuda pendiente.

```sql
SELECT ROUND(100.0 * SUM(is_overdue) / NULLIF(COUNT(*), 0), 2) AS tasa_retraso
FROM olap.fact_loans;
```

### 3.6. Estado de reservas
Distribución de reservas activas, completadas y canceladas. Visualización: Dona. Total: 1.350; activas 61,26%, completadas 30,22%, canceladas 8,52%.

SQL orientativo (confirmar nombre de tabla y columna):

```sql
SELECT <estado_reserva> AS estado, COUNT(*) AS cantidad
FROM olap.fact_holds
GROUP BY <estado_reserva>;
```

### 3.7. Préstamos por mes
Evolución mensual del volumen de préstamos durante 2023–2024. Visualización: Línea con tendencia. Permite identificar picos y cambios de actividad. Consulta equivalente sobre OLTP:

```sql
SELECT DATE_TRUNC('month', loan_date)::date AS mes, COUNT(*) AS prestamos
FROM public.loans
GROUP BY 1 ORDER BY 1;
```

### 3.8. Catálogo sin movimiento por tipo
Compara materiales con y sin préstamos durante 2024, agrupados por tipo. Visualización: Barras apiladas al 100%. Resultados: revistas 16 con movimiento y 1 sin movimiento; DVD 38 y 1; libros 140 y 4. Total: 194 de 200 con movimiento (97%).

SQL orientativo: confirmar dimensión de materiales, clave y fecha del préstamo. La granularidad debe ser la misma que la del gráfico original (título/material, no ejemplar físico si son entidades diferentes).

```sql
WITH movimiento AS (
    SELECT DISTINCT <clave_material> AS material_key
    FROM olap.fact_loans
    WHERE <fecha_prestamo> >= DATE '2024-01-01'
      AND <fecha_prestamo> < DATE '2025-01-01'
)
SELECT d.<tipo_material> AS tipo,
       COUNT(*) FILTER (WHERE m.material_key IS NOT NULL) AS con_prestamos,
       COUNT(*) FILTER (WHERE m.material_key IS NULL) AS sin_prestamos
FROM olap.<dimension_materiales> d
LEFT JOIN movimiento m ON d.<clave_material> = m.material_key
GROUP BY 1;
```

## 4. Pestaña Ranking

### 4.1. Top 10 títulos más solicitados
Compara préstamos totales y reservas activas por título. Visualización: Barras agrupadas. Permite identificar títulos con alta demanda. Agregar cada tabla de hechos por separado evita multiplicar registros al unir préstamos y reservas.

```sql
WITH prestamos AS (
    SELECT <clave_titulo> AS titulo_key, COUNT(*) AS prestamos_totales
    FROM olap.fact_loans GROUP BY 1
), reservas AS (
    SELECT <clave_titulo> AS titulo_key, COUNT(*) AS reservas_activas
    FROM olap.fact_holds WHERE <estado_reserva> = 'active' GROUP BY 1
)
SELECT d.<nombre_titulo> AS titulo,
       COALESCE(p.prestamos_totales, 0) AS prestamos_totales,
       COALESCE(r.reservas_activas, 0) AS reservas_activas
FROM olap.<dimension_titulos> d
LEFT JOIN prestamos p ON p.titulo_key = d.<clave_titulo>
LEFT JOIN reservas r ON r.titulo_key = d.<clave_titulo>
ORDER BY prestamos_totales DESC, reservas_activas DESC, d.<clave_titulo>
LIMIT 10;
```

SQL orientativo: confirmar claves, tablas y criterio de orden original.

### 4.2. Títulos con más reservas que copias
Identifica títulos cuya demanda activa supera la cantidad de copias. Visualización: Barras horizontales apiladas (reservas cubiertas por copias y sin cubrir). La comparación con copias totales no garantiza disponibilidad inmediata.

```sql
WITH reservas AS (
    SELECT <clave_titulo> AS titulo_key, COUNT(*) AS reservas_activas
    FROM olap.fact_holds WHERE <estado_reserva> = 'active' GROUP BY 1
), copias AS (
    SELECT <clave_titulo> AS titulo_key, COUNT(*) AS total_copias
    FROM <tabla_ejemplares> GROUP BY 1
)
SELECT d.<nombre_titulo> AS titulo,
       LEAST(r.reservas_activas, COALESCE(c.total_copias, 0)) AS cubiertas_por_copias,
       GREATEST(r.reservas_activas - COALESCE(c.total_copias, 0), 0) AS sin_cubrir
FROM reservas r
JOIN olap.<dimension_titulos> d ON d.<clave_titulo> = r.titulo_key
LEFT JOIN copias c ON c.titulo_key = r.titulo_key
WHERE r.reservas_activas > COALESCE(c.total_copias, 0)
ORDER BY sin_cubrir DESC;
```

SQL orientativo; confirmar ubicación de este gráfico si se mantuvo en KPIs.

### 4.3. Top 10 socios con mayor actividad
Identifica los socios con más préstamos y compara el total con los préstamos con retraso. Visualización: Barras horizontales agrupadas, sin apilamiento; mostrar los diez socios sin categoría Other. Se usan identificadores en vez de nombres para reducir exposición de datos personales.

```sql
SELECT CONCAT('Socio ', m.member_key) AS socio,
       COUNT(l.loan_key) AS total_prestamos,
       SUM(l.is_overdue) AS prestamos_con_retraso
FROM olap.fact_loans l
JOIN olap.dim_members m ON l.member_key = m.member_key
GROUP BY m.member_key
ORDER BY total_prestamos DESC, m.member_key
LIMIT 10;
```

## 5. Pestaña Segmentación

### 5.1. Socios activos con movimiento real (KPI 1)
Cantidad de socios clasificados como activos que realizaron préstamos durante el período de análisis. Visualización: Número. Resultado mostrado: 81. Confirmar período y criterio exacto de actividad en la pregunta guardada. Ejemplo para 2024:

```sql
SELECT COUNT(DISTINCT m.member_key) AS socios_activos_con_movimiento
FROM olap.dim_members m
JOIN olap.fact_loans l ON l.member_key = m.member_key
WHERE <condicion_socio_activo>
  AND l.<fecha_prestamo> >= DATE '2024-01-01'
  AND l.<fecha_prestamo> < DATE '2025-01-01';
```

### 5.2. Tasa de participación de socios activos (KPI 2)
Proporción de socios activos que realizaron al menos un préstamo durante el período, respecto de todos los socios activos. Visualización: Número con sufijo %. Resultado mostrado: 100%. SQL orientativo para 2024:

```sql
SELECT ROUND(100.0 * COUNT(DISTINCT l.member_key) /
       NULLIF(COUNT(DISTINCT m.member_key), 0), 2) AS tasa_participacion
FROM olap.dim_members m
LEFT JOIN olap.fact_loans l ON l.member_key = m.member_key
    AND l.<fecha_prestamo> >= DATE '2024-01-01'
    AND l.<fecha_prestamo> < DATE '2025-01-01'
WHERE <condicion_socio_activo>;
```

### 5.3. Tasa de retención de socios (KPI 3)
Proporción de socios con préstamos en 2023 que también realizaron préstamos en 2024. Visualización: Número con sufijo %. Resultado mostrado: 100%; confirmar definición original y filtros.

```sql
WITH socios_2023 AS (
    SELECT DISTINCT member_key FROM olap.fact_loans
    WHERE <fecha_prestamo> >= DATE '2023-01-01'
      AND <fecha_prestamo> < DATE '2024-01-01'
), socios_2024 AS (
    SELECT DISTINCT member_key FROM olap.fact_loans
    WHERE <fecha_prestamo> >= DATE '2024-01-01'
      AND <fecha_prestamo> < DATE '2025-01-01'
)
SELECT ROUND(100.0 * COUNT(b.member_key) /
       NULLIF(COUNT(*), 0), 2) AS tasa_retencion
FROM socios_2023 a LEFT JOIN socios_2024 b ON a.member_key = b.member_key;
```

### 5.4. Frecuencia de uso y retrasos según antigüedad (P6)
Compara préstamos promedio por socio y tasa de retraso por segmento. Visualización: Combinado, barras para promedio y línea para tasa, eje secundario de 0 a 100. Los socios antiguos muestran mayor frecuencia que los recientes; la tasa de retraso es elevada en todos los grupos.

```sql
SELECT CASE m.cohort_segment
           WHEN 'Old' THEN 'Antiguos'
           WHEN 'Recent' THEN 'Recientes'
           WHEN 'No date' THEN 'Sin fecha de alta'
           ELSE 'Desconocido' END AS segmento,
       COUNT(DISTINCT m.member_key) AS total_socios,
       COUNT(l.loan_key) AS total_prestamos,
       ROUND(COUNT(l.loan_key)::numeric /
             NULLIF(COUNT(DISTINCT m.member_key), 0), 2) AS promedio_prestamos,
       ROUND(100.0 * SUM(l.is_overdue) /
             NULLIF(COUNT(l.loan_key), 0), 2) AS tasa_retraso
FROM olap.dim_members m
LEFT JOIN olap.fact_loans l ON m.member_key = l.member_key
GROUP BY m.cohort_segment
ORDER BY CASE m.cohort_segment WHEN 'Old' THEN 1 WHEN 'Recent' THEN 2
         WHEN 'No date' THEN 3 ELSE 4 END;
```

### 5.5. Distribución de socios por antigüedad
Describe la composición de los segmentos. Visualización: Dona, dimensión `segmento`, métrica `cantidad_socios`. Resultados: recientes 60%, antiguos 26%, sin fecha 14%.

```sql
SELECT CASE cohort_segment WHEN 'Recent' THEN 'Recientes'
           WHEN 'Old' THEN 'Antiguos' WHEN 'No date' THEN 'Sin fecha de alta'
           ELSE 'Desconocido' END AS segmento,
       COUNT(*) AS cantidad_socios,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS porcentaje
FROM olap.dim_members
GROUP BY cohort_segment ORDER BY cantidad_socios DESC;
```

## 6. Validación y limitaciones

### 6.1. Contraste OLTP y OLAP

```sql
SELECT is_overdue, COUNT(*) AS cantidad
FROM olap.fact_loans GROUP BY is_overdue;

SELECT COUNT(*) AS total_prestamos,
       COUNT(*) FILTER (WHERE return_date IS NULL) AS sin_devolver,
       COUNT(*) FILTER (WHERE return_date > due_date) AS devueltos_con_retraso,
       COUNT(*) FILTER (WHERE return_date <= due_date) AS devueltos_a_tiempo,
       COUNT(*) FILTER (WHERE return_date IS NULL AND due_date < CURRENT_DATE) AS pendientes_vencidos
FROM public.loans;
```

Resultados: 3.300 préstamos, 2.799 devueltos tarde, 60 devueltos a tiempo y 441 pendientes vencidos. Los 3.240 retrasos coinciden en ambos modelos a nivel agregado. Esto no prueba correspondencia fila por fila. La fecha de corte debe documentarse para reproducir el resultado.

### 6.2. Duración de los préstamos

```sql
SELECT ROUND(AVG(due_date - loan_date), 2) AS promedio_plazo_permitido,
       ROUND(AVG(return_date - loan_date), 2) AS promedio_duracion_real,
       ROUND(AVG(return_date - due_date), 2) AS promedio_retraso
FROM public.loans WHERE return_date IS NOT NULL;
```

Plazo medio: 6,97 días; duración real: 22,63 días; diferencia neta: 15,66 días. La generación sintética mediante Monte Carlo puede explicar parte de la elevada tasa de retrasos. No interpretar como evidencia del comportamiento de una biblioteca real.

### 6.3. Calidad de datos

```sql
SELECT cohort_segment, COUNT(*) AS cantidad_socios
FROM olap.dim_members GROUP BY cohort_segment;
```

14 de 100 socios están clasificados sin fecha de alta. Mantener esta categoría explícita. Las tasas de participación y retención del 100% requieren confirmar denominadores, filtros y períodos; la simulación puede contribuir a estos valores.

## 7. Conclusiones y próximos pasos

- Priorizar materiales con reservas que superan la cantidad de copias.
- Revisar los seis materiales sin movimiento en 2024.
- Analizar los plazos de devolución y distinguir retrasos históricos de pendientes vencidos.
- Comparar segmentos considerando su tamaño y la falta de fechas de alta.
- Recuperar el SQL original de cada pregunta de Metabase, reemplazar los marcadores pendientes y contrastar los resultados antes de considerar definitiva esta documentación.
- No incluir credenciales de PostgreSQL ni de Metabase en el repositorio.
