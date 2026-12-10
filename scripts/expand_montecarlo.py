"""
Ampliación sintética del dataset transaccional (OLTP) de la biblioteca mediante
simulación Monte Carlo con semilla fija.

Genera registros nuevos para:
  - public.loans (3.000 préstamos por defecto)
  - public.holds (1.200 reservas por defecto)

Modela popularidad desigual entre socios e ítems (distribución log-normal),
estacionalidad mensual, plazos de vencimiento normales, duración real de
préstamo log-normal y estados válidos de reserva en formato compatible con
PostgreSQL.
"""

import os
import numpy as np
import pandas as pd
import psycopg2 # type: ignore
from psycopg2.extras import execute_values # pyright: ignore[reportMissingModuleSource]


def get_connection():
    """Abre una conexión a PostgreSQL usando variables de entorno."""
    return psycopg2.connect(
        host=os.getenv("POSTGRES_HOST", "localhost"),
        port=int(os.getenv("POSTGRES_PORT", "5433")),
        dbname=os.getenv("POSTGRES_DB", "library_lending"),
        user=os.getenv("POSTGRES_USER", "library_user"),
        password=os.getenv("POSTGRES_PASSWORD", ""),
    )


def fetch_existing_ids(cur, table_name: str) -> np.ndarray:
    """Obtiene los IDs primarios existentes de una tabla base en public."""
    cur.execute(f"SELECT id FROM public.{table_name} ORDER BY id;")
    rows = cur.fetchall()
    if not rows:
        raise RuntimeError(f"La tabla public.{table_name} no tiene registros base.")
    return np.array([r[0] for r in rows], dtype=int)


def fetch_hold_statuses(cur) -> tuple[list[str], list[float]]:
    """
    Lee los valores de status existentes en public.holds para respetar
    posibles constraints CHECK y longitudes (varchar(9)).
    """
    cur.execute(
        """
        SELECT status, COUNT(*) AS cnt
        FROM public.holds
        WHERE status IS NOT NULL
        GROUP BY status
        ORDER BY cnt DESC;
        """
    )
    rows = cur.fetchall()
    if rows:
        statuses = [r[0] for r in rows]
        counts = np.array([r[1] for r in rows], dtype=float)
        probs = (counts / counts.sum()).tolist()
        return statuses, probs

    # Respaldo estándar (<= 9 caracteres) si la tabla estuviera vacía
    return ["fulfilled", "expired", "cancelled", "active"], [0.55, 0.25, 0.12, 0.08]


def build_entity_probabilities(
    rng: np.random.Generator, n_members: int, n_items: int
) -> tuple[np.ndarray, np.ndarray]:
    """
    Calcula probabilidades de selección con cola larga (log-normal) para
    representar socios más activos e ítems más demandados.
    """
    member_weights = rng.lognormal(mean=0.0, sigma=0.7, size=n_members)
    member_probs = member_weights / member_weights.sum()

    item_weights = rng.lognormal(mean=0.0, sigma=0.9, size=n_items)
    item_probs = item_weights / item_weights.sum()

    return member_probs, item_probs


def sample_seasonal_dates(rng: np.random.Generator, n_rows: int) -> pd.Series:
    """Genera fechas entre 2023 y 2024 con ponderación estacional por mes."""
    month_weights = np.array(
        [1.05, 0.85, 0.90, 1.00, 1.00, 0.95, 1.00, 1.10, 1.00, 1.05, 1.05, 0.95]
    )
    month_probs = month_weights / month_weights.sum()

    months = rng.choice(np.arange(1, 13), size=n_rows, p=month_probs)
    years = rng.choice([2023, 2024], size=n_rows)
    days_in_month = rng.integers(1, 29, size=n_rows)  # 1..28 evita fechas inválidas

    return pd.to_datetime({"year": years, "month": months, "day": days_in_month})


def generate_loans_df(
    rng: np.random.Generator,
    member_ids: np.ndarray,
    item_ids: np.ndarray,
    member_probs: np.ndarray,
    item_probs: np.ndarray,
    n_loans: int = 3000,
) -> pd.DataFrame:
    """Construye un DataFrame listo para insertar en public.loans."""
    sampled_members = rng.choice(member_ids, size=n_loans, p=member_probs)
    sampled_items = rng.choice(item_ids, size=n_loans, p=item_probs)
    loan_dates = sample_seasonal_dates(rng, n_loans)

    # Plazo teórico de préstamo: distribución normal acotada entre 0 y 14 días
    due_days = np.clip(np.round(rng.normal(loc=7, scale=4, size=n_loans)), 0, 14).astype(int)
    due_dates = loan_dates + pd.to_timedelta(due_days, unit="D")

    # 88% de préstamos devueltos; duración real modelada con log-normal
    is_returned = rng.random(size=n_loans) < 0.88
    duration_days = np.clip(
        np.round(rng.lognormal(mean=3.05, sigma=0.35, size=n_loans)), 0, 45
    ).astype(int)

    raw_return_dates = loan_dates + pd.to_timedelta(duration_days, unit="D")
    return_dates = [
        dt.date() if returned else None
        for dt, returned in zip(raw_return_dates, is_returned)
    ]

    return pd.DataFrame(
        {
            "member_id": sampled_members.astype(int),
            "item_id": sampled_items.astype(int),
            "loan_date": loan_dates.dt.date,
            "due_date": due_dates.dt.date,
            "return_date": return_dates,
        }
    )


def generate_holds_df(
    rng: np.random.Generator,
    member_ids: np.ndarray,
    item_ids: np.ndarray,
    member_probs: np.ndarray,
    item_probs: np.ndarray,
    statuses: list[str],
    status_probs: list[float],
    n_holds: int = 1200,
) -> pd.DataFrame:
    """
    Construye un DataFrame listo para insertar en public.holds.
    Usa un sesgo más marcado en item_probs para reflejar que las reservas
    se concentran aún más en los títulos más solicitados.
    """
    hot_item_probs = np.power(item_probs, 1.25)
    hot_item_probs /= hot_item_probs.sum()

    sampled_members = rng.choice(member_ids, size=n_holds, p=member_probs)
    sampled_items = rng.choice(item_ids, size=n_holds, p=hot_item_probs)
    placed_dates = sample_seasonal_dates(rng, n_holds)
    sampled_statuses = rng.choice(statuses, size=n_holds, p=status_probs)

    return pd.DataFrame(
        {
            "member_id": sampled_members.astype(int),
            "item_id": sampled_items.astype(int),
            "placed_date": placed_dates.dt.date,
            "status": sampled_statuses,
        }
    )


def bulk_insert(cur, table_name: str, columns: list[str], df: pd.DataFrame) -> int:
    """Inserta filas por lotes en PostgreSQL usando execute_values."""
    records = list(df[columns].itertuples(index=False, name=None))
    cols_sql = ", ".join(columns)
    query = f"INSERT INTO public.{table_name} ({cols_sql}) VALUES %s"
    execute_values(cur, query, records, page_size=1000)
    return len(records)


def expand_dataset(n_loans: int = 3000, n_holds: int = 1200, seed: int = 42) -> None:
    """Orquesta la lectura de entidades base, simulación Monte Carlo y carga en DB."""
    rng = np.random.default_rng(seed=seed)

    with get_connection() as conn:
        with conn.cursor() as cur:
            member_ids = fetch_existing_ids(cur, "members")
            item_ids = fetch_existing_ids(cur, "catalogue_items")
            hold_statuses, hold_status_probs = fetch_hold_statuses(cur)

            member_probs, item_probs = build_entity_probabilities(
                rng, len(member_ids), len(item_ids)
            )

            df_loans = generate_loans_df(
                rng=rng,
                member_ids=member_ids,
                item_ids=item_ids,
                member_probs=member_probs,
                item_probs=item_probs,
                n_loans=n_loans,
            )

            df_holds = generate_holds_df(
                rng=rng,
                member_ids=member_ids,
                item_ids=item_ids,
                member_probs=member_probs,
                item_probs=item_probs,
                statuses=hold_statuses,
                status_probs=hold_status_probs,
                n_holds=n_holds,
            )

            inserted_loans = bulk_insert(
                cur,
                "loans",
                ["member_id", "item_id", "loan_date", "due_date", "return_date"],
                df_loans,
            )
            inserted_holds = bulk_insert(
                cur,
                "holds",
                ["member_id", "item_id", "placed_date", "status"],
                df_holds,
            )

        conn.commit()

    print(
        f"OK — Insertados {inserted_loans} préstamos y {inserted_holds} reservas "
        f"(semilla={seed})."
    )


if __name__ == "__main__":
    expand_dataset(n_loans=3000, n_holds=1200, seed=42)