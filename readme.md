# Sistema de Gestión y Analítica de Biblioteca (OLTP, OLAP & BI)

Plataforma integral de datos diseñada para modelar, poblar, transformar y analizar la operativa de una biblioteca. El proyecto abarca desde el diseño transaccional (OLTP) y la generación de datos sintéticos mediante simulación estadística, hasta un modelo dimensional tipo galaxia (OLAP), despliegue en la nube (AWS EC2) y visualización ejecutiva en Metabase.

---

## 1. Arquitectura General del Proyecto

El flujo de datos sigue una arquitectura de extremo a extremo dividida en cuatro capas principales:

1. **Capa Transaccional (`public` - OLTP):** Base de datos relacional en **PostgreSQL 16** que gestiona socios, ítems del catálogo, ejemplares, préstamos y reservas.
2. **Simulación y Poblado de Datos:** Script en **Python** (`scripts/expand_montecarlo.py`) basado en métodos de **Monte Carlo** y distribuciones estadísticas (pesos log-normales de popularidad, estacionalidad mensual y tiempos de devolución realistas) que expande el dataset base a **3.300 préstamos** y **1.350 reservas**.
3. **Capa Analítica (`olap` - Esquema Galaxia):** Modelo dimensional construido mediante consultas CTAS (`db/olap/galaxy_schema.sql`) dentro del mismo clúster de PostgreSQL. Consta de **2 tablas de hechos** (`fact_loans`, `fact_holds`) que comparten **3 dimensiones conformadas** (`dim_date`, `dim_members`, `dim_catalogue_items`).
4. **Visualización y BI (Metabase):** Tablero interactivo organizado en tres ejes analíticos (**KPIs**, **Ranking** y **Segmentación**), desplegado en contenedores Docker y accesible vía web.

---

## 2. Stack Tecnológico

* **Base de Datos:** PostgreSQL 16 (`postgres:16`)
* **Administración DB:** pgAdmin 4 (`dpage/pgadmin4`)
* **Procesamiento y Simulación:** Python 3 (`numpy`, `pandas`, `psycopg2`)
* **Visualización / BI:** Metabase (`metabase/metabase`)
* **Contenedores y Orquestación:** Docker & Docker Compose (con volúmenes persistentes aislados)
* **Infraestructura Cloud:** AWS EC2 (instancia con 4 GiB de RAM, almacenamiento EBS persistente y Elastic IP)

---

## 3. Estructura del Repositorio

```text
├── db/
│   ├── init/                  # Scripts DDL/DML del esquema transaccional base
│   └── olap/
│       └── galaxy_schema.sql  # Script CTAS para generar el esquema galaxia (olap)
├── reports/
│       └── informe.pdf        # informe
│       └── presentacion.pdf   # presentacion
├── scripts/
│   └── expand_montecarlo.py   # Generación sintética de préstamos y reservas
├── .env.example               # Archivo de guia para crear .env
├── docker-compose.yml         # Definición de servicios (PostgreSQL, pgAdmin, Metabase)
├── requirements.txt           # Dependencias de Python
├── README.md                  # Vista general del proyecto (este archivo)
├── local.md                   # Guía de levantamiento y ejecución en entorno local
└── dashboard.md               # Documentación detallada de KPIs, métricas y SQL del tablero
```

---

## 4. Flujo de Ejecución (Pipeline)

Para reproducir el entorno completo desde cero (tanto en local como en servidor), los pasos siguen un orden estricto de dependencias:

1. **Infraestructura:** Crear el archivo `.env` con el `.env.example` de guia, levantar los contenedores con `docker compose up -d` y verificar que PostgreSQL acepte conexiones.
2. **Esquema Base (OLTP):** Ejecutar el script SQL inicial para crear las tablas transaccionales en `public`.
3. **Expansión de Datos:** Crear y activar un entorno virtual (`.venv`), cargar variables de entorno (`.env`) y ejecutar `python scripts/expand_montecarlo.py`.
4. **Modelo Dimensional (OLAP):** Ejecutar `db/olap/galaxy_schema.sql` para materializar las dimensiones y tablas de hechos en el esquema `olap`.
5. **Explotación Analítica:** Conectar Metabase a PostgreSQL y consultar el esquema `olap` para alimentar los tableros.

---

## 5. Principales Hallazgos e Insights del Análisis

* **Volumen y Morosidad:** Sobre 3.300 préstamos y 1.350 reservas analizadas, se observa una tasa de retraso del **98,18%** (3.240 préstamos con retraso histórico o vencidos sin devolver), explicada por plazos de préstamo cortos (~7 días promedio) frente a tiempos reales de devolución simulados (~22,6 días promedio) y préstamos históricos abiertos de 2023–2024.
* **Utilización del Catálogo:** El **97%** del catálogo (194 de 200 materiales) registró movimiento durante 2024, destacándose libros (140 con movimiento / 4 sin movimiento), DVDs (38 / 1) y revistas (16 / 1).
* **Segmentación de Socios:** La base de 100 socios se compone de un **60% recientes**, **26% antiguos** y **14% sin fecha de alta registrada**. Los socios antiguos presentan mayor frecuencia promedio de préstamos que los recientes, manteniéndose tasas de retraso elevadas en todos los segmentos.
* **Demanda vs. Disponibilidad:** El análisis cruzado entre `fact_loans` y `fact_holds` permite detectar títulos cuya demanda de reservas activas supera la cantidad de copias disponibles, facilitando la priorización de compras o reposiciones.

---

## 6. Documentación Complementaria

* **Despliegue y ejecución local:** Consultar [`local.md`](./local.md) para instrucciones detalladas de variables de entorno, Docker y puesta en marcha en desarrollo.
* **Diccionario de métricas y tablero BI:** Consultar [`dashboard.md`](./dashboard.md) para el detalle técnico de cada visualización, fórmulas de KPIs y consultas SQL asociadas.

---

## 7. Seguridad y Buenas Prácticas

* Las credenciales de base de datos, pgAdmin y claves de sesión se gestionan exclusivamente mediante archivos `.env` excluidos del control de versiones (`.gitignore`).
* En las visualizaciones de ranking de socios se utilizan identificadores subrogados (`member_key`) en lugar de nombres reales para minimizar la exposición de datos personales.