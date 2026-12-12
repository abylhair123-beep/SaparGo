"""Уведомления по билетам авиа/ЖД.

- Билет оплачен -> Telegram администратору («выпишите билет») + письмо клиенту
  («оплата получена, билет оформляется»).
- Билет выписан -> письмо клиенту с номером билета, местами и ссылкой на PDF.

Работает со снимком данных (dict), а не с ORM-объектом, и отправляет в фоновом
потоке, чтобы не задерживать вебхук xPayment и ответ администратору.
"""
import html
import logging
import threading
from typing import Any, Dict

from app.core.config import settings
from app.notifications.providers import email_provider, telegram_provider

logger = logging.getLogger(__name__)


def _price(amount: int) -> str:
    return f"{amount:,}".replace(",", " ") + " ₸"


def snapshot(ticket) -> Dict[str, Any]:
    """Снимок билета для отправки после закрытия сессии БД."""
    f = ticket.flight
    return {
        "id": ticket.id,
        "is_train": bool(f and f.transport_type == "train"),
        "route": f"{f.departure_city} → {f.arrival_city}" if f else "",
        "flight_number": f"{f.carrier_name} {f.flight_number}" if f else "",
        "departure": f.departure_time.strftime("%d.%m.%Y %H:%M") if f else "",
        "departure_point": f.departure_airport if f else "",
        "customer_name": ticket.customer_name,
        "customer_phone": ticket.customer_phone,
        "customer_email": ticket.customer_email,
        "passengers": list(ticket.passengers or []),
        "passengers_count": ticket.passengers_count,
        "total_price": ticket.total_price,
        "ticket_number": ticket.ticket_number or "",
        "seat_numbers": ticket.seat_numbers or "",
        "ticket_file_url": ticket.ticket_file_url or "",
    }


def _passengers_text(data: Dict[str, Any]) -> str:
    rows = data["passengers"] or [
        {"full_name": data["customer_name"], "document_number": "", "birth_date": None}
    ]
    out = []
    for i, p in enumerate(rows, 1):
        line = f"{i}. {p.get('full_name', '')}"
        if p.get("document_number"):
            line += f", док. {p['document_number']}"
        if p.get("birth_date"):
            line += f", д.р. {p['birth_date']}"
        out.append(line)
    return "\n".join(out)


def _send_paid(data: Dict[str, Any]) -> None:
    kind = "ЖД" if data["is_train"] else "Авиа"
    e = html.escape
    tg = (
        f"🎫 <b>Оплачен билет {e(data['id'])} ({kind}) — нужно выписать</b>\n\n"
        f"{e(data['flight_number'])}\n{e(data['route'])}, {e(data['departure'])}\n"
        f"Пассажиров: {data['passengers_count']}, сумма: <b>{_price(data['total_price'])}</b>\n\n"
        f"{e(_passengers_text(data))}\n\n"
        f"Контакт: {e(data['customer_name'])}, {e(data['customer_phone'])}, {e(data['customer_email'])}\n"
        f"Выписать: {settings.site_url.rstrip('/')}{settings.api_v1_prefix}/tickets/admin/panel"
    )
    telegram_provider.send(to=settings.tickets_telegram_chat_id, message=tg)

    if data["customer_email"]:
        app = settings.public_app_name
        text = (
            f"Здравствуйте, {data['customer_name']}!\n\n"
            f"Оплата {_price(data['total_price'])} за билет {data['id']} получена.\n"
            f"{data['flight_number']}, {data['route']}, отправление {data['departure']} (местное время).\n\n"
            f"Сейчас мы оформляем билет у перевозчика. Номер билета и места придут "
            f"отдельным письмом, обычно в течение 2 часов (ночью — утром).\n\n"
            f"С уважением, команда {app}."
        )
        email_provider.send(
            to=data["customer_email"],
            subject=f"{app}: оплата билета {data['id']} получена",
            message=text,
        )


def _send_issued(data: Dict[str, Any]) -> None:
    if not data["customer_email"]:
        return
    app = settings.public_app_name
    lines = [
        f"Здравствуйте, {data['customer_name']}!",
        "",
        "Ваш билет выписан.",
        f"Номер билета: {data['ticket_number']}",
    ]
    if data["seat_numbers"]:
        lines.append(f"Места: {data['seat_numbers']}")
    lines += [
        f"{data['flight_number']}, {data['route']}",
        f"Отправление: {data['departure']} (местное время), {data['departure_point']}",
        "",
        "Пассажиры:",
        _passengers_text(data),
    ]
    if data["ticket_file_url"]:
        lines += ["", f"Билет (PDF): {data['ticket_file_url']}"]
    lines += [
        "",
        "Возьмите в дорогу удостоверение личности или паспорт, указанные при покупке.",
        "",
        f"С уважением, команда {app}.",
    ]
    email_provider.send(
        to=data["customer_email"],
        subject=f"{app}: ваш билет {data['ticket_number']} — {data['route']}",
        message="\n".join(lines),
    )


def _run(fn, data: Dict[str, Any]) -> None:
    def target():
        try:
            fn(data)
        except Exception:  # уведомление не должно ломать оплату/выписку
            logger.exception("[tickets] не удалось отправить уведомление по билету %s", data.get("id"))

    threading.Thread(target=target, daemon=True).start()


def notify_ticket_paid(ticket) -> None:
    _run(_send_paid, snapshot(ticket))


def notify_ticket_issued(ticket) -> None:
    _run(_send_issued, snapshot(ticket))
