"""Окно продаж билетов.

Время рейсов хранится как местное время Казахстана (как напечатано в билете),
без часового пояса. Казахстан с 01.03.2024 живёт в едином поясе UTC+5.
"""
from datetime import datetime, timedelta, timezone

from app.core.config import settings

KZ_TZ = timezone(timedelta(hours=5))


def kz_now() -> datetime:
    """Текущее время Казахстана без tzinfo — для сравнения со временем рейсов."""
    return datetime.now(KZ_TZ).replace(tzinfo=None)


def naive(dt: datetime) -> datetime:
    """Время рейса без tzinfo; время с поясом переводим в казахстанское."""
    if dt.tzinfo is not None:
        return dt.astimezone(KZ_TZ).replace(tzinfo=None)
    return dt


def sales_close_at() -> datetime:
    """Рейсы, отправляющиеся раньше этого момента, уже не продаются."""
    return kz_now() + timedelta(hours=settings.tickets_sales_close_hours)


def sales_open(flight) -> bool:
    return naive(flight.departure_time) > sales_close_at()
