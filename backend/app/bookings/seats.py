"""Учёт мест тура: места занимает только оплаченная (или подтверждённая) бронь."""
import logging

from app.bookings.models import Booking
from app.core.cache import cache

logger = logging.getLogger("app")

# Статусы, при которых бронь держит места тура
SEAT_HOLDING_STATUSES = frozenset({"paid", "confirmed", "voucher_issued", "completed"})
# Все статусы брони, которые можно выставить вручную
BOOKING_STATUSES = frozenset({"pending", "new", "cancelled"}) | SEAT_HOLDING_STATUSES


def check_status_change(booking: Booking, new_status: str, user) -> None:
    """Проверка ручной смены статуса брони (турфирма или админ).

    Турфирма не может «подтвердить» или отметить оплаченной бронь, за которую
    клиент ещё не заплатил: оплату отмечает только платёжная система (xPayment)
    или администратор. Иначе в кабинете неоплаченная заявка выглядела как продажа,
    занимала места и по ней можно было выдать билеты.
    """
    from fastapi import HTTPException

    if new_status not in BOOKING_STATUSES:
        raise HTTPException(
            status_code=400,
            detail="Недопустимый статус. Разрешены: " + ", ".join(sorted(BOOKING_STATUSES)),
        )
    if getattr(user, "role", None) == "admin":
        return
    if new_status in SEAT_HOLDING_STATUSES and booking.status not in SEAT_HOLDING_STATUSES:
        raise HTTPException(
            status_code=400,
            detail="Клиент ещё не оплатил эту бронь. Подтвердить её можно после поступления оплаты.",
        )


def seats_available(booking: Booking) -> bool:
    tour = booking.tour
    return tour is None or tour.seats_left is None or tour.seats_left >= booking.guests_count


def apply_seat_change(booking: Booking, old_status: str, new_status: str) -> None:
    """Списывает/возвращает места тура при переходе брони между статусами."""
    tour = booking.tour
    if tour is None or tour.seats_left is None:
        return
    was_holding = old_status in SEAT_HOLDING_STATUSES
    now_holding = new_status in SEAT_HOLDING_STATUSES
    if now_holding and not was_holding:
        if tour.seats_left < booking.guests_count:
            # Деньги уже получены — бронь не отменяем, но агентству нужно разобраться
            logger.warning(
                "[seats] овербукинг: бронь %s на %s чел., у тура %s осталось %s мест",
                booking.id, booking.guests_count, tour.id, tour.seats_left,
            )
        tour.seats_left = max(0, tour.seats_left - booking.guests_count)
    elif was_holding and not now_holding:
        tour.seats_left += booking.guests_count
    else:
        return
    cache.delete_pattern("sapar:cache:tours:*")
