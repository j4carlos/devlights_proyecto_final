# Sistema de Gestión y Análisis de Préstamos de Biblioteca (TP Ingeniería de Datos)

Proyecto final del bootcamp 5 de devlight, base de datos transaccional **Library Lending**. El proyecto abarca la ingesta y ampliación realista de datos operativos (OLTP) mediante simulación Monte Carlo, la transformación (ETL) hacia un modelo estrella analítico (OLAP) en un esquema separado dentro de PostgreSQL, y la visualización de KPIs de gestión en Metabase, todo orquestado con Docker.

## Estructura del Repositorio

```text
library-tp-dataeng/
├── .env.example
├── .gitignore
├── docker-compose.yml
├── README.md
├── db/
│   └── init/
│       └── library-lending-v4-sql-postgres.sql
└── scripts/
    └── expand_montecarlo.py
```

### Descripción de componentes
* **`docker-compose.yml`**: Orquesta los servicios de PostgreSQL 16 (base OLTP y OLAP), pgAdmin 4 (administración) y Metabase (BI) con volúmenes persistentes.
* **`.env.example`**: Plantilla de variables de entorno requeridas para configurar puertos y credenciales.
* **`db/init/`**: Scripts SQL de inicialización automática ejecutados al crear el volumen de PostgreSQL por primera vez.
* **`scripts/`**: Scripts en Python para la generación de carga transaccional mediante simulación Monte Carlo y procesos ETL.

## Inicio Rápido (Local)

1. Copiar la plantilla de variables de entorno y completar credenciales:
   ```bash
   cp .env.example .env
   ```
2. Levantar los contenedores en segundo plano:
   ```bash
   docker compose up -d
   ```
3. Acceder a los servicios:
   * **Metabase:** `http://localhost:3000`
   * **pgAdmin:** `http://localhost:5050`