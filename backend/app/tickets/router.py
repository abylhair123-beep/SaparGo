from datetime import datetime, timedelta, timezone
from functools import lru_cache
from pathlib import Path
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query, status
from fastapi.responses import HTMLResponse
from sqlalchemy import desc, func
from sqlalchemy.orm import Session

from app.auth.models import User
from app.database import get_db
from app.dependencies import get_current_admin, get_current_buyer, get_current_user_optional
from app.payments.models import Payment
from app.tickets.models import TicketBooking, TicketFlight
from app.tickets.notifications import notify_ticket_issued
from app.tickets.sales import kz_now, naive, sales_close_at, sales_open
from app.tickets.schemas import (
    CityOption,
    TicketBookingAdminResponse,
    TicketBookingCreate,
    TicketBookingResponse,
    TicketFlightCreate,
    TicketFlightResponse,
    TicketFlightUpdate,
    TicketIssueRequest,
)

router = APIRouter(prefix="/tickets", tags=["Билеты: Авиа & ЖД"])

SEARCH_DAYS_AHEAD = 7
_PANEL_HTML = Path(__file__).parent / "admin_panel.html"

POPULAR_CITIES = [
    CityOption(city="Алматы", airport_code="ALA", country="Казахстан", is_popular=True),
    CityOption(city="Астана", airport_code="NQZ", country="Казахстан", is_popular=True),
    CityOption(city="Шымкент", airport_code="CIT", country="Казахстан", is_popular=True),
    CityOption(city="Актау", airport_code="SCO", country="Казахстан", is_popular=True),
    CityOption(city="Анталья", airport_code="AYT", country="Турция", is_popular=True),
    CityOption(city="Дубай", airport_code="DXB", country="ОАЭ", is_popular=True),
    CityOption(city="Стамбул", airport_code="IST", country="Турция", is_popular=True),
    CityOption(city="Ташкент", airport_code="TAS", country="Узбекистан", is_popular=True),
    CityOption(city="Актобе", airport_code="AKX", country="Казахстан", is_popular=False),
    CityOption(city="Караганда", airport_code="KGF", country="Казахстан", is_popular=False),
]


@router.get("/cities", response_model=List[CityOption])
def get_ticket_cities(db: Session = Depends(get_db)):
    """Города для поиска: популярные + все города из рейсов, которые сейчас в продаже."""
    known = {c.city.lower() for c in POPULAR_CITIES}
    extra: List[CityOption] = []
    rows = (
        db.query(TicketFlight.departure_city, TicketFlight.arrival_city)
        .filter(TicketFlight.is_active.is_(True), TicketFlight.departure_time > sales_close_at())
        .all()
    )
    for dep, arr in rows:
        for city in (dep, arr):
            name = (city or "").strip()
            if name and name.lower() not in known:
                known.add(name.lower())
                extra.append(CityOption(city=name, airport_code="", country="", is_popular=False))
    return POPULAR_CITIES + sorted(extra, key=lambda c: c.city)


@router.get("/search", response_model=List[TicketFlightResponse])
def search_tickets(
    departure_city: Optional[str] = Query(None, description="Город вылета / отправления"),
    arrival_city: Optional[str] = Query(None, description="Город прилёта / назначения"),
    date: Optional[str] = Query(None, description="Дата поездки YYYY-MM-DD"),
    transport_type: str = Query("all", description="all, flight, train"),
    seat_class: Optional[str] = Query(None, description="all, economy, business, coupe, talgo"),
    direct_only: bool = Query(False, description="Только прямые рейсы без пересадок"),
    has_baggage: bool = Query(False, description="Только с включенным багажом"),
    max_price: Optional[int] = Query(None, description="Максимальная цена в ₸"),
    sort_by: str = Query("price_asc", description="price_asc, price_desc, duration_asc, time_asc"),
    limit: int = Query(50, ge=1, le=100),
    db: Session = Depends(get_db),
):
    """Поиск авиарейсов и ЖД поездов с фильтрацией по городам, датам, багажу и ценам."""
    query = db.query(TicketFlight).filter(
        TicketFlight.is_active.is_(True),
        TicketFlight.available_seats > 0,
        # уже улетевшие / уехавшие и те, у которых закрылась продажа, не показываем
        TicketFlight.departure_time > sales_close_at(),
    )

    if date:
        try:
            day = datetime.strptime(date, "%Y-%m-%d")
        except ValueError:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="date: формат YYYY-MM-DD")
        # Рейсы с выбранной даты и на 7 дней вперёд: при ручном выставлении билетов
        # рейсов на конкретный день мало, а так покупатель видит ближайшие варианты.
        query = query.filter(
            TicketFlight.departure_time >= day,
            TicketFlight.departure_time < day + timedelta(days=SEARCH_DAYS_AHEAD),
        )

    if transport_type and transport_type != "all":
        query = query.filter(TicketFlight.transport_type == transport_type)

    if departure_city and departure_city != "Все":
        query = query.filter(TicketFlight.departure_city.ilike(f"%{departure_city}%"))

    if arrival_city and arrival_city != "Все":
        query = query.filter(TicketFlight.arrival_city.ilike(f"%{arrival_city}%"))

    if seat_class and seat_class != "all":
        query = query.filter(TicketFlight.seat_class == seat_class)

    if direct_only:
        query = query.filter(TicketFlight.is_direct.is_(True))

    if has_baggage:
        query = query.filter(TicketFlight.baggage_included.is_(True))

    if max_price:
        query = query.filter(TicketFlight.price <= max_price)

    # Сортировка
    if sort_by == "price_asc":
        query = query.order_by(TicketFlight.price.asc())
    elif sort_by == "price_desc":
        query = query.order_by(TicketFlight.price.desc())
    elif sort_by == "duration_asc":
        query = query.order_by(TicketFlight.duration_minutes.asc())
    else:
        query = query.order_by(TicketFlight.departure_time.asc())

    flights = query.limit(limit).all()
    return flights


@router.get("/{flight_id}", response_model=TicketFlightResponse)
def get_ticket_flight(flight_id: str, db: Session = Depends(get_db)):
    """Детальная информация о конкретном авиарейсе или поезде."""
    flight = db.query(TicketFlight).filter(TicketFlight.id == flight_id).first()
    if not flight:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Рейс не найден")
    return flight


@router.post("/book", response_model=TicketBookingResponse, status_code=status.HTTP_201_CREATED)
def book_ticket(
    payload: TicketBookingCreate,
    current_user: User = Depends(get_current_buyer),
    db: Session = Depends(get_db),
):
    """
    Оформление билета. Билет создаётся в статусе "pending" (ждёт оплаты).
    Оплата: POST /payments/initiate с ticketBookingId -> Kaspi через xPayment.
    Статус "paid" и списание мест — только после подтверждения оплаты xPayment.
    """
    if not payload.terms_accepted:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Для покупки билета требуется согласие с Правилами перевозки и обработкой персональных данных (Закон РК № 94-V)",
        )

    flight = db.query(TicketFlight).filter(TicketFlight.id == payload.flight_id).first()
    if not flight or not flight.is_active:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Выбранный рейс не найден или снят с продажи")
    if not sales_open(flight):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Продажа на этот рейс уже закрыта")

    if flight.available_seats < payload.passengers_count:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Недостаточно мест на рейсе: доступно {flight.available_seats}",
        )

    # Данные каждого пассажира нужны, чтобы выписать билет у перевозчика
    if payload.passengers:
        if len(payload.passengers) != payload.passengers_count:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Укажите данные всех пассажиров: нужно {payload.passengers_count}, передано {len(payload.passengers)}",
            )
        passengers = [p.model_dump() for p in payload.passengers]
    elif payload.passengers_count == 1:
        passengers = [{
            "full_name": payload.customer_name.strip(),
            "document_number": payload.document_number.strip(),
            "birth_date": None,
        }]
    else:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Укажите ФИО и номер документа каждого пассажира",
        )

    # Номер билета и места не выдумываем: их вносит администратор после выписки
    # билета у перевозчика (POST /tickets/admin/bookings/{id}/issue).
    booking = TicketBooking(
        flight_id=flight.id,
        user_id=current_user.id,
        customer_name=payload.customer_name.strip(),
        customer_phone=payload.customer_phone.strip(),
        customer_email=payload.customer_email.strip(),
        document_number=payload.document_number.strip(),
        passengers_count=payload.passengers_count,
        passengers=passengers,
        total_price=flight.price * payload.passengers_count,
        payment_method="Kaspi Pay",
        status="pending",
        ticket_number="",
        seat_numbers=None,
        created_at=datetime.now(timezone.utc),
    )
    db.add(booking)
    db.commit()
    db.refresh(booking)

    return booking


@router.get("/bookings/me", response_model=List[TicketBookingResponse])
def get_my_ticket_bookings(
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """Билеты текущего пользователя. Без входа — пустой список (данные пассажиров не раскрываются)."""
    if current_user is None:
        return []
    return (
        db.query(TicketBooking)
        .filter((TicketBooking.user_id == current_user.id) | (TicketBooking.customer_email == current_user.email))
        .order_by(desc(TicketBooking.created_at))
        .all()
    )


# ==================== АДМИНИСТРАТОР: выставление рейсов и выписка билетов ====================


@lru_cache(maxsize=1)
def _panel_html() -> str:
    return _PANEL_HTML.read_text(encoding="utf-8")


@router.get("/admin/panel", response_class=HTMLResponse, include_in_schema=False)
def admin_panel() -> HTMLResponse:
    """Веб-панель администратора: рейсы/поезда и выписка оплаченных билетов.
    Сама страница публичная, но все данные она получает только после входа администратора."""
    return HTMLResponse(_panel_html(), headers={"Cache-Control": "no-store", "X-Robots-Tag": "noindex"})


def _apply_duration(flight: TicketFlight) -> None:
    flight.departure_time = naive(flight.departure_time)
    flight.arrival_time = naive(flight.arrival_time)
    if not flight.duration_minutes or flight.duration_minutes <= 0:
        minutes = int((flight.arrival_time - flight.departure_time).total_seconds() // 60)
        if minutes <= 0:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Время прибытия раньше отправления: укажите длительность в минутах",
            )
        flight.duration_minutes = minutes


@router.get("/admin/flights", response_model=List[TicketFlightResponse])
def admin_list_flights(
    include_past: bool = Query(False, description="Показать и прошедшие рейсы"),
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Все рейсы и поезда (включая снятые с продажи)."""
    query = db.query(TicketFlight)
    if not include_past:
        query = query.filter(TicketFlight.departure_time > kz_now() - timedelta(days=1))
    return query.order_by(TicketFlight.departure_time.asc()).all()


@router.post("/admin/flights", response_model=TicketFlightResponse, status_code=status.HTTP_201_CREATED)
def admin_create_flight(
    payload: TicketFlightCreate,
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Выставить рейс/поезд на продажу."""
    flight = TicketFlight(**payload.model_dump())
    _apply_duration(flight)
    flight.created_at = datetime.now(timezone.utc)
    db.add(flight)
    db.commit()
    db.refresh(flight)
    return flight


@router.patch("/admin/flights/{flight_id}", response_model=TicketFlightResponse)
def admin_update_flight(
    flight_id: str,
    payload: TicketFlightUpdate,
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Изменить рейс: цену, места, время, снять с продажи (is_active=false)."""
    flight = db.query(TicketFlight).filter(TicketFlight.id == flight_id).first()
    if not flight:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Рейс не найден")
    changes = payload.model_dump(exclude_unset=True)
    times_changed = "departure_time" in changes or "arrival_time" in changes
    for key, value in changes.items():
        setattr(flight, key, value)
    if flight.is_direct:
        flight.stops_count = 0
    if times_changed and "duration_minutes" not in changes:
        flight.duration_minutes = 0  # пересчитать по новому времени
    _apply_duration(flight)
    db.commit()
    db.refresh(flight)
    return flight


@router.delete("/admin/flights/{flight_id}", response_model=TicketFlightResponse)
def admin_deactivate_flight(
    flight_id: str,
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Снять рейс с продажи. Рейс не удаляется: проданные по нему билеты остаются."""
    flight = db.query(TicketFlight).filter(TicketFlight.id == flight_id).first()
    if not flight:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Рейс не найден")
    flight.is_active = False
    db.commit()
    db.refresh(flight)
    return flight


def _admin_booking(ticket: TicketBooking, db: Session) -> TicketBookingAdminResponse:
    payment = (
        db.query(Payment)
        .filter(Payment.ticket_booking_id == ticket.id)
        .order_by(desc(Payment.created_at))
        .first()
    )
    # успешный платёж важнее последней неудачной попытки
    paid = (
        db.query(Payment)
        .filter(Payment.ticket_booking_id == ticket.id, Payment.status.in_(("success", "partially_refunded", "refunded")))
        .order_by(desc(Payment.created_at))
        .first()
    )
    payment = paid or payment
    res = TicketBookingAdminResponse.model_validate(ticket)
    res.payment_id = payment.id if payment else None
    res.payment_status = payment.status if payment else None
    return res


@router.get("/admin/bookings", response_model=List[TicketBookingAdminResponse])
def admin_list_bookings(
    status_filter: Optional[str] = Query(None, alias="status", description="pending, paid, issued, cancelled"),
    limit: int = Query(200, ge=1, le=1000),
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Заказы билетов. status=paid — оплаченные, которые нужно выписать."""
    query = db.query(TicketBooking)
    if status_filter:
        query = query.filter(TicketBooking.status == status_filter)
    tickets = query.order_by(desc(TicketBooking.created_at)).limit(limit).all()
    return [_admin_booking(t, db) for t in tickets]


@router.get("/admin/summary")
def admin_summary(_admin: User = Depends(get_current_admin), db: Session = Depends(get_db)):
    """Сколько оплаченных билетов ждут выписки и сколько рейсов в продаже."""
    to_issue = db.query(func.count(TicketBooking.id)).filter(TicketBooking.status == "paid").scalar()
    on_sale = (
        db.query(func.count(TicketFlight.id))
        .filter(TicketFlight.is_active.is_(True), TicketFlight.departure_time > sales_close_at())
        .scalar()
    )
    return {"to_issue": to_issue or 0, "flights_on_sale": on_sale or 0}


@router.post("/admin/bookings/{booking_id}/issue", response_model=TicketBookingAdminResponse)
def admin_issue_ticket(
    booking_id: str,
    payload: TicketIssueRequest,
    _admin: User = Depends(get_current_admin),
    db: Session = Depends(get_db),
):
    """Выписка билета: внести номер билета от перевозчика (и места, ссылку на PDF).
    Можно вызывать повторно, чтобы исправить данные уже выписанного билета."""
    ticket = db.query(TicketBooking).filter(TicketBooking.id == booking_id).first()
    if not ticket:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Заказ не найден")
    if ticket.status not in ("paid", "issued"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Выписать можно только оплаченный билет (оплата ещё не поступила или заказ отменён)",
        )
    url = (payload.ticket_file_url or "").strip()
    if url and not url.lower().startswith(("https://", "http://")):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Ссылка на билет должна начинаться с https://")

    ticket.ticket_number = payload.ticket_number.strip()
    ticket.seat_numbers = (payload.seat_numbers or "").strip() or None
    ticket.ticket_file_url = url or None
    if payload.admin_note is not None:
        ticket.admin_note = payload.admin_note.strip() or None
    ticket.status = "issued"
    ticket.issued_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(ticket)
    if payload.notify_customer:
        notify_ticket_issued(ticket)
    return _admin_booking(ticket, db)
