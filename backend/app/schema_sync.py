"""Доращивание схемы PostgreSQL на старте.

`Base.metadata.create_all` создаёт только отсутствующие таблицы и не добавляет
новые колонки в уже существующие. На проде БД создана раньше, чем появились
реферальная программа и другие поля, поэтому запросы к новым колонкам
(например, bookings.referral_partner_id) падают с UndefinedColumn → 500.

Здесь для каждой таблицы из моделей сравниваем колонки с реальными в БД и
добавляем недостающие через ADD COLUMN IF NOT EXISTS. Операция идемпотентна и
ничего не удаляет и не меняет у существующих колонок.
"""
import logging

from sqlalchemy import inspect, text
from sqlalchemy.engine import Engine
from sqlalchemy.sql.schema import Column

from app.database import Base

logger = logging.getLogger(__name__)


def _default_sql(column: Column, engine: Engine) -> str | None:
    """SQL-литерал для DEFAULT из скалярного python-дефолта колонки, иначе None."""
    if column.server_default is not None and hasattr(column.server_default, "arg"):
        arg = column.server_default.arg
        return str(arg.compile(dialect=engine.dialect)) if hasattr(arg, "compile") else f"'{arg}'"
    default = column.default
    if default is None or not getattr(default, "is_scalar", False):
        return None
    value = default.arg
    if isinstance(value, bool):
        return "TRUE" if value else "FALSE"
    if isinstance(value, (int, float)):
        return str(value)
    if isinstance(value, str):
        return "'" + value.replace("'", "''") + "'"
    return None


def ensure_model_columns(engine: Engine) -> list[str]:
    """Добавляет в существующие таблицы колонки, описанные в моделях, но отсутствующие в БД."""
    if engine.dialect.name != "postgresql":
        return []  # sqlite в тестах/локально создаётся целиком через create_all

    inspector = inspect(engine)
    existing_tables = set(inspector.get_table_names())
    added: list[str] = []

    with engine.begin() as conn:
        for table in Base.metadata.sorted_tables:
            if table.name not in existing_tables:
                continue  # create_all создаст таблицу целиком
            existing_cols = {c["name"] for c in inspector.get_columns(table.name)}
            for column in table.columns:
                if column.name in existing_cols:
                    continue
                col_type = column.type.compile(dialect=engine.dialect)
                ddl = f'ALTER TABLE "{table.name}" ADD COLUMN IF NOT EXISTS "{column.name}" {col_type}'
                default_sql = _default_sql(column, engine)
                if default_sql is not None:
                    ddl += f" DEFAULT {default_sql}"
                    if not column.nullable:
                        ddl += " NOT NULL"
                # Без дефолта NOT NULL на непустой таблице добавить нельзя — оставляем nullable.
                conn.execute(text(ddl))
                for fk in column.foreign_keys:
                    ref = fk.column
                    ondelete = f" ON DELETE {fk.ondelete}" if fk.ondelete else ""
                    cname = f"fk_{table.name}_{column.name}"[:63]
                    conn.execute(text(
                        f'DO $$ BEGIN '
                        f'ALTER TABLE "{table.name}" ADD CONSTRAINT "{cname}" FOREIGN KEY ("{column.name}") '
                        f'REFERENCES "{ref.table.name}" ("{ref.name}"){ondelete}; '
                        f'EXCEPTION WHEN duplicate_object THEN NULL; END $$'
                    ))
                if column.index:
                    iname = f"ix_{table.name}_{column.name}"[:63]
                    conn.execute(text(f'CREATE INDEX IF NOT EXISTS "{iname}" ON "{table.name}" ("{column.name}")'))
                added.append(f"{table.name}.{column.name}")

    if added:
        logger.warning("Схема БД дополнена недостающими колонками: %s", ", ".join(added))
    return added
