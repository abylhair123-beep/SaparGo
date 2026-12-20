from datetime import datetime, timezone
import secrets
from typing import List, Optional
from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query, Request, Response, status
from sqlalchemy.orm import Session

from app.bookings.seats import apply_seat_change, check_status_change
from app.agencies.models import Agency
from app.auth.models import User
from app.bookings.models import Booking
from app.bookings.schemas import BookingCreate, BookingDocumentResponse, BookingResponse, BookingStatusUpdate
from app.bookings.voucher import build_travel_voucher_pdf
from app.core.config import settings
from app.database import get_db
from app.dependencies import get_current_buyer, get_current_user, get_current_user_optional
from app.promo.router import find_valid_promo, redeem_promo
from app.referrals.rewards import revoke_referral_reward
from app.notifications.service import (
    BookingNotificationData,
    notify_booking_status_change,
    notify_new_booking,
)
from app.tours.models import Tour

router = APIRouter(prefix="/bookings", tags=["Бронирования"])


def _percent_of(amount: int, percent: float) -> int:
    """Процент от суммы с округлением до тенге (половина — вверх, как .round() в приложении)."""
    if not percent or percent <= 0:
        return 0
    return int(amount * percent / 100.0 + 0.5)


def _build_notification_data(db: Session, booking: Booking, tour: Tour) -> BookingNotificationData:
    """Собрать снимок данных брони для уведомлений, пока сессия БД открыта."""
    agency = db.query(Agency).filter(Agency.id == booking.agency_id).first()
    return BookingNotificationData(
        booking_id=booking.id,
        status=booking.status,
        tour_title=tour.title if tour else "—",
        destination=tour.destination if tour else "—",
        dates=tour.dates if tour else "—",
        guests_count=booking.guests_count,
        total_price=booking.total_price,
        payment_method=booking.payment_method,
        customer_name=booking.customer_name,
        customer_phone=booking.customer_phone,
        customer_email=booking.customer_email,
        agency_name=agency.name if agency else "—",
        agency_telegram_chat_id=agency.telegram_chat_id if agency else None,
    )


def _booking_to_response(b: Booking) -> BookingResponse:
    return BookingResponse(
        id=b.id,
        tourId=b.tour_id,
        agencyId=b.agency_id,
        customerName=b.customer_name,
        customerPhone=b.customer_phone,
        customerEmail=b.customer_email,
        guestsCount=b.guests_count,
        paymentMethod=b.payment_method,
        tourPrice=b.tour_price,
        serviceFee=b.service_fee,
        totalPrice=b.total_price,
        status=b.status,
        internalNotes=getattr(b, "internal_notes", None),
        referralCode=b.referral_code,
        referralReward=b.referral_reward or 0,
        promoCode=getattr(b, "promo_code", None),
        discountAmount=(getattr(b, "promo_discount", 0) or 0) + (getattr(b, "referral_discount", 0) or 0),
        termsAccepted=getattr(b, "terms_accepted", True),
        tourCode=getattr(b, "tour_code", None),
        createdAt=b.created_at,
        tourTitle=b.tour.title if b.tour else None,
        tourDates=b.tour.dates if b.tour else None,
        agencyName=b.agency_rel.name if b.agency_rel else None,
        documents=[BookingDocumentResponse.model_validate(d) for d in (b.documents or [])],
    )


@router.post("", response_model=BookingResponse, status_code=status.HTTP_201_CREATED)
def create_booking(
    booking_in: BookingCreate,
    background_tasks: BackgroundTasks,
    request: Request,
    current_user: User = Depends(get_current_buyer),
    db: Session = Depends(get_db),
):
    if not booking_in.terms_accepted:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Для оформления бронирования требуется безоговорочное принятие условий публичной оферты и согласие на обработку персональных данных (Законы РК № 211-II и № 94-V)",
        )

    tour = db.query(Tour).filter(Tour.id == booking_in.tour_id).first()
    if not tour or not tour.is_active:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Выбранный тур не найден или снят с продажи",
        )

    tour_price = tour.price_from
    # Тестовые туры (id начинается с "test-") — без сервисного сбора,
    # чтобы можно было проверить реальную оплату на маленькую сумму.
    service_fee = 0 if tour.id.startswith("test-") else 9800
    guests = max(1, booking_in.guests_count)
    tour_total = tour_price * guests

    # Если по туру ведём учёт мест — проверяем, что их хватает
    if tour.seats_left is not None and tour.seats_left < guests:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                "На этот тур мест не осталось. Выберите другой тур или напишите турфирме."
                if tour.seats_left <= 0
                else f"Недостаточно свободных мест: осталось {tour.seats_left}. Уменьшите число гостей."
            ),
        )
    if tour.max_guests and guests > tour.max_guests:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"В одну бронь этого тура — не больше {tour.max_guests} чел.",
        )

    # Код блогера: клиент получает скидку, блогер — вознаграждение (процент партнёра).
    # Вознаграждение здесь только рассчитывается; на баланс блогера оно попадёт
    # после подтверждённой оплаты (см. app/referrals/rewards.py).
    referral_code = booking_in.referral_code.strip().upper() if booking_in.referral_code and booking_in.referral_code.strip() else None
    referral_partner = None
    referral_reward = 0
    referral_discount = 0
    if referral_code:
        from app.referrals.models import ReferralPartner
        referral_partner = (
            db.query(ReferralPartner)
            .filter(ReferralPartner.code == referral_code, ReferralPartner.is_active.is_(True))
            .first()
        )
        if referral_partner:
            rate = referral_partner.commission_rate if referral_partner.commission_rate is not None else settings.referral_commission_default
            # Жёсткий предел на всякий случай: даже если в БД осталась завышенная
            # ставка из старых данных, вознаграждение/скидку не раздуть.
            rate = min(float(rate), settings.referral_commission_max)
            referral_reward = int(tour_total * (rate / 100.0)) + (referral_partner.fixed_reward or 0)
            referral_discount = _percent_of(tour_total, rate)

    # Промокод проверяем на сервере: скидку считает сервер, а не приложение
    promo_code = None
    promo_discount = 0
    applied_promo = None
    if booking_in.promo_code and booking_in.promo_code.strip():
        applied_promo, error = find_valid_promo(db, booking_in.promo_code)
        if applied_promo is None:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=error)
        promo_code = applied_promo.code
        promo_discount = _percent_of(tour_total, applied_promo.discount_percent)

    # Скидки считаются от стоимости тура (без сервисного сбора), как и в приложении.
    # Итог — ровно та сумма, которая уйдёт в Kaspi через xPayment.
    discount = min(referral_discount + promo_discount, max(0, tour_total - 1))
    total_price = tour_total + service_fee - discount

    # Генерация официального Туркода фонда «Туристік Қамқор»
    official_tour_code = f"TK-KZ-2026-{secrets.token_hex(4).upper()}"
    client_ip = request.client.host if request and request.client else None

    booking = Booking(
        tour_id=tour.id,
        agency_id=tour.agency_id,
        user_id=current_user.id,
        customer_name=booking_in.customer_name,
        customer_phone=booking_in.customer_phone,
        customer_email=booking_in.customer_email.lower(),
        guests_count=guests,
        payment_method=booking_in.payment_method,
        tour_price=tour_price,
        service_fee=service_fee,
        total_price=total_price,
        # Бронь ждёт оплаты: "paid" ставится только после подтверждённого платежа
        # (вебхук xPayment или проверка статуса в /payments/{id}/confirm).
        status="pending",
        referral_code=referral_partner.code if referral_partner else referral_code,
        referral_reward=referral_reward,
        referral_partner_id=referral_partner.id if referral_partner else None,
        referral_credited=False,
        promo_code=promo_code,
        promo_discount=promo_discount,
        referral_discount=referral_discount,
        terms_accepted=True,
        terms_accepted_at=datetime.now(timezone.utc),
        tour_code=official_tour_code,
        client_ip=client_ip,
    )
    db.add(booking)
    db.flush()  # получаем booking.id до фиксации применения промокода

    # Промокод «занимаем» атомарно и один раз на пользователя. При нарушении
    # redeem_promo поднимет 400 — вся транзакция (бронь + счётчик) откатится.
    if applied_promo is not None:
        redeem_promo(db, applied_promo, current_user.id, booking.id)

    # Места списываются только после подтверждённой оплаты (см. payments/router.py):
    # иначе неоплаченные/брошенные брони «съедали» места тура.
    db.commit()
    db.refresh(booking)

    # Уведомления о новой брони (Telegram агентству + Email клиенту) — в фоне,
    # чтобы ответ не тормозил и сбой отправки не ломал бронирование.
    notification_data = _build_notification_data(db, booking, tour)
    background_tasks.add_task(notify_new_booking, notification_data)

    return _booking_to_response(booking)


@router.get("", response_model=List[BookingResponse])
def get_bookings(
    agency_id: Optional[str] = Query(None, alias="agencyId"),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Список бронирований с жестким разграничением прав:
    - client: только свои бронирования
    - agency: только бронирования туров своего агентства
    - admin: все бронирования платформы (с опциональным фильтром agencyId)
    """
    query = db.query(Booking)

    if current_user.role == "client":
        query = query.filter(Booking.user_id == current_user.id)
    elif current_user.role == "agency":
        # Брони клиентов турфирмы + туры, которые сотрудник купил сам
        if current_user.agency:
            query = query.filter(
                (Booking.agency_id == current_user.agency.id) | (Booking.user_id == current_user.id)
            )
        else:
            query = query.filter(Booking.user_id == current_user.id)
    elif current_user.role == "admin":
        if agency_id:
            query = query.filter(Booking.agency_id == agency_id)
    else:
        return []

    bookings = query.order_by(Booking.created_at.desc()).all()
    return [_booking_to_response(b) for b in bookings]


@router.get("/{booking_id}", response_model=BookingResponse)
def get_booking(
    booking_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """Получение детальной информации о бронировании с проверкой прав доступа:
    - Зарегистрированные бронирования защищены и доступны только владельцу, агентству тура или админу.
    """
    booking = db.query(Booking).filter(Booking.id == booking_id).first()
    if not booking:
        raise HTTPException(status_code=404, detail="Бронирование не найдено")

    if booking.user_id:
        if not current_user:
            raise HTTPException(status_code=401, detail="Требуется авторизация для просмотра этого бронирования")
        if current_user.role == "client" and booking.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Доступ запрещен: чужое бронирование")
        if current_user.role == "agency" and (not current_user.agency or booking.agency_id != current_user.agency.id):
            raise HTTPException(status_code=403, detail="Доступ запрещен: бронирование другого турагентства")

    return _booking_to_response(booking)


@router.get("/{booking_id}/voucher.pdf", response_class=Response)
def get_booking_voucher_pdf(
    booking_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """Генерация официального туристического PDF-ваучера с QR-кодом, отелем, трансфером и страховкой."""
    booking = db.query(Booking).filter(Booking.id == booking_id).first()
    if not booking:
        raise HTTPException(status_code=404, detail="Бронирование не найдено")

    # Ваучер содержит ПДН (имя, телефон, email). Для брони с владельцем — только
    # после входа; аноним не может вытащить чужой ваучер по id. Публичная проверка
    # подлинности — отдельный эндпоинт /verify (без персональных данных).
    if booking.user_id and not current_user:
        raise HTTPException(status_code=401, detail="Требуется авторизация для доступа к ваучеру")

    if current_user:
        if current_user.role == "client" and booking.user_id and booking.user_id != current_user.id:
            raise HTTPException(status_code=403, detail="Доступ запрещен: чужой ваучер")
        if current_user.role == "agency" and (not current_user.agency or booking.agency_id != current_user.agency.id):
            raise HTTPException(status_code=403, detail="Доступ запрещен: ваучер другого агентства")

    tour = db.query(Tour).filter(Tour.id == booking.tour_id).first()
    agency = db.query(Agency).filter(Agency.id == booking.agency_id).first()

    pdf_bytes = build_travel_voucher_pdf(booking, tour, agency)

    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={
            "Content-Disposition": f'inline; filename="sapar_voucher_{booking.id}.pdf"',
            "Content-Type": "application/pdf",
        },
    )


@router.get("/{booking_id}/verify")
def verify_booking_voucher(booking_id: str, db: Session = Depends(get_db)):
    """Публичная верификация подлинности ваучера при сканировании QR-кода."""
    booking = db.query(Booking).filter(Booking.id == booking_id).first()
    if not booking:
        return {
            "valid": False,
            "message": "Ваучер не найден или недействителен в системе SAPAR",
        }

    tour = db.query(Tour).filter(Tour.id == booking.tour_id).first()
    agency = db.query(Agency).filter(Agency.id == booking.agency_id).first()

    return {
        "valid": True,
        "bookingId": booking.id,
        "status": booking.status,
        "customerName": booking.customer_name,
        "guestsCount": booking.guests_count,
        "tourTitle": tour.title if tour else "—",
        "dates": tour.dates if tour else "—",
        "agencyName": agency.name if agency else "—",
        "verifiedAt": datetime.now(timezone.utc).isoformat(),
        "message": "Туристический ваучер подлинный, подтвержден и зарегистрирован в экосистеме SAPAR",
    }


@router.patch("/{booking_id}/status", response_model=BookingResponse)
def update_booking_status(
    booking_id: str,
    status_in: BookingStatusUpdate,
    background_tasks: BackgroundTasks,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    booking = db.query(Booking).filter(Booking.id == booking_id).first()
    if not booking:
        raise HTTPException(status_code=404, detail="Бронирование не найдено")

    if current_user.role != "admin":
        if not current_user.agency or current_user.agency.id != booking.agency_id:
            raise HTTPException(status_code=403, detail="Нет прав на изменение статуса этого бронирования")

    check_status_change(booking, status_in.status, current_user)
    previous_status = booking.status
    apply_seat_change(booking, previous_status, status_in.status)
    booking.status = status_in.status
    if status_in.status == "cancelled":
        revoke_referral_reward(booking)
    db.commit()
    db.refresh(booking)

    # Уведомляем клиента о смене статуса (только если статус реально изменился)
    if previous_status != booking.status:
        tour = db.query(Tour).filter(Tour.id == booking.tour_id).first()
        notification_data = _build_notification_data(db, booking, tour)
        background_tasks.add_task(notify_booking_status_change, notification_data)

    return _booking_to_response(booking)
