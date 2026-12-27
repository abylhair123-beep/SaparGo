from datetime import datetime, timezone
import json
import uuid
import logging
import threading
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, Request, Response, status
from fastapi.concurrency import run_in_threadpool
from sqlalchemy import event
from sqlalchemy.orm import Session

from app.auth.models import User
from app.bookings.models import Booking
from app.bookings.seats import SEAT_HOLDING_STATUSES, apply_seat_change, seats_available
from app.referrals.rewards import credit_referral_reward, revoke_referral_reward
from app.core.config import settings
from app.database import get_db
from app.dependencies import get_current_admin, get_current_user_optional
from app.payments.models import Payment, XPaymentWebhookDelivery
from app.payments.providers import get_payment_provider
from app.tickets.models import TICKET_PAID_STATUSES, TicketBooking
from app.payments.providers.xpayment import XPaymentError, XPaymentProvider
from app.payments.schemas import (
    PaymentInitiateRequest,
    PaymentInitiateResponse,
    PaymentRefundRequest,
    PaymentRefundResponse,
    PaymentStatusResponse,
)

router = APIRouter(prefix="/payments", tags=["Платежи (Kaspi Pay через xPayment)"])

# Статус платежа xPayment -> (Payment.status, Booking.status | None)
_XPAYMENT_ORDER_STATUS = {
    "COMPLETED": ("success", "paid"),
    "REFUNDED": ("refunded", "cancelled"),
    "PARTIALLY_REFUNDED": ("partially_refunded", None),
    "EXPIRED": ("failed", None),
    "CANCELLED": ("failed", None),
    "FAILED": ("failed", None),
}


logger = logging.getLogger("app")


def _apply_xpayment_status(db: Session, payment: Payment, data: dict) -> None:
    """
    Применяет статус платежа, прочитанный из xPayment (GET /v2/payments/{id}),
    к нашему Payment и Booking. Деньги считаются полученными только если
    статус COMPLETED и сумма совпадает с суммой платежа у нас.
    """
    raw_status = str(data.get("status", "")).upper()
    mapping = _XPAYMENT_ORDER_STATUS.get(raw_status)
    if not mapping:
        return
    if raw_status == "COMPLETED":
        try:
            paid_amount = int(data.get("amount") or 0)
        except (TypeError, ValueError):
            paid_amount = 0
        if paid_amount != payment.amount:
            logger.error(
                "[xPayment] сумма не совпадает: платёж %s, ожидали %s, xPayment вернул %s — бронь не помечена оплаченной",
                payment.id, payment.amount, data.get("amount"),
            )
            return
    if payment.status in ("refunded", "partially_refunded") and raw_status not in ("REFUNDED", "PARTIALLY_REFUNDED"):
        # возврат уже оформлен — запоздавшие события его не отменяют
        return
    pay_status, booking_status = mapping
    if payment.status == "refunded" and pay_status == "partially_refunded":
        return  # полный возврат уже учтён, запоздавшее событие о частичном не откатывает его
    payment.status = pay_status
    payment.updated_at = datetime.now(timezone.utc)
    if booking_status:
        _set_order_status(db, payment, booking_status)


def _notify_paid_after_commit(db: Session, booking: Booking) -> None:
    """Письмо клиенту и Telegram турфирме об оплате — только после записи в БД
    и в отдельном потоке, чтобы сбой почты не ломал вебхук xPayment."""
    from app.bookings.router import _build_notification_data
    from app.notifications.service import notify_booking_paid

    data = _build_notification_data(db, booking, booking.tour)

    def _send(_session) -> None:
        def _run() -> None:
            try:
                notify_booking_paid(data)
            except Exception:
                logger.exception("[notify] не удалось отправить уведомление об оплате %s", data.booking_id)

        threading.Thread(target=_run, daemon=True).start()

    event.listen(db, "after_commit", _send, once=True)


def _set_order_status(db: Session, payment: Payment, booking_status: str) -> None:
    """Переносит статус оплаты на заказ: бронь тура или билет."""
    if payment.booking_id:
        booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
        if booking and booking.status != booking_status:
            newly_paid = booking_status == "paid" and booking.status not in SEAT_HOLDING_STATUSES
            apply_seat_change(booking, booking.status, booking_status)
            booking.status = booking_status
            if newly_paid:
                _notify_paid_after_commit(db, booking)
        if booking:
            # Вознаграждение блогеру — только за реально полученные деньги
            if booking_status == "paid":
                credit_referral_reward(booking)
            elif booking_status == "cancelled":
                revoke_referral_reward(booking)
    if payment.ticket_booking_id:
        ticket = db.query(TicketBooking).filter(TicketBooking.id == payment.ticket_booking_id).first()
        if ticket is None or ticket.status == booking_status:
            return
        was_paid = ticket.status in TICKET_PAID_STATUSES
        if booking_status == "paid" and was_paid:
            return  # повтор события об оплате: выписанный билет не откатываем в «оплачен»
        # Места списываем только когда билет реально оплачен, и возвращаем при отмене
        if booking_status == "paid" and ticket.flight:
            ticket.flight.available_seats = max(0, ticket.flight.available_seats - ticket.passengers_count)
        elif booking_status == "cancelled" and was_paid and ticket.flight:
            ticket.flight.available_seats += ticket.passengers_count
        ticket.status = booking_status


_XPAYMENT_ERROR_TEXTS = {
    "KASPI_CLIENT_NOT_FOUND": "Этот номер не зарегистрирован в Kaspi. Укажите номер, к которому привязан Kaspi, или выберите оплату по Kaspi QR.",
    "INVALID_PHONE": "Неверный номер телефона. Укажите номер Kaspi в формате +7XXXXXXXXXX.",
}


def _friendly_payment_error(raw: str) -> str:
    """Понятный клиенту текст вместо кода ошибки xPayment."""
    for code, text in _XPAYMENT_ERROR_TEXTS.items():
        if code in raw:
            return text
    if "номер телефона" in raw:
        return raw
    return "Не удалось создать оплату Kaspi. Попробуйте ещё раз или выберите другой способ (Kaspi QR / счёт)."


def _guard_payment_access(db: Session, payment: Payment, current_user: Optional[User]) -> None:
    """Залогиненный пользователь видит/трогает только свой платёж (или платёж
    своего агентства); админ — любой. Без токена не блокируем: старые версии
    приложения не шлют его в confirm/cancel, а id платежа — случайный."""
    if current_user is None or current_user.role == "admin":
        return
    if payment.user_id and payment.user_id == current_user.id:
        return
    if payment.booking_id and current_user.agency:
        booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
        if booking and booking.agency_id == current_user.agency.id:
            return
    raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Это не ваш платёж")


def _payment_to_status_response(p: Payment) -> PaymentStatusResponse:
    return PaymentStatusResponse(
        paymentId=p.id,
        bookingId=p.booking_id,
        ticketBookingId=p.ticket_booking_id,
        amount=p.amount,
        currency=p.currency,
        provider=p.provider,
        status=p.status,
        externalTransactionId=p.external_transaction_id,
        createdAt=p.created_at,
        updatedAt=p.updated_at,
    )


@router.get("/config-status", tags=["Платежи (Kaspi Pay через xPayment)"])
def get_payment_config_status():
    """
    Возвращает состояние интеграции Kaspi Pay через xPayment.
    Показывает, работает ли платежная система в тестовом режиме или боевом API.
    """
    xpayment_provider = XPaymentProvider()
    return {
        "xpayment": {
            "name": "Kaspi Pay через xPayment (QR-ссылка и счёт на телефон)",
            "isConfigured": xpayment_provider.is_configured,
            "isTestMode": xpayment_provider.is_test_mode,
            "environment": xpayment_provider.expected_environment,
            # Текст проблемы в настройках (без значений ключей) или null, если всё готово
            "configProblem": xpayment_provider.config_problem(),
            "deviceName": settings.xpayment_device_name,
            "apiUrl": settings.xpayment_base_url,
            "supportedMethods": ["Kaspi QR", "Счёт на телефон Kaspi"],
            "activationHint": "XPAYMENT_ENV=live, боевой ключ xapi_…, XPAYMENT_DEVICE_NAME=<имя боевой кассы> и XPAYMENT_WEBHOOK_SECRET в backend/.env",
        },
        "compliance": {
            "publicOffer": f"{settings.site_url}/legal/offer",
            "refundPolicy": f"{settings.site_url}/legal/refund",
            "privacyPolicy": f"{settings.site_url}/legal/privacy",
            "status": "ready_for_bank_review",
        },
    }


@router.post("/initiate", response_model=PaymentInitiateResponse, status_code=status.HTTP_201_CREATED)
def initiate_payment(
    req: PaymentInitiateRequest,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """
    Инициализация платежа Kaspi Pay через xPayment (QR-ссылка или счёт на телефон).
    Генерирует счет на оплату, Kaspi QR и ссылку на оплату.
    """
    booking = None
    ticket = None
    if req.booking_id:
        booking = db.query(Booking).filter(Booking.id == req.booking_id).first()
        if not booking:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Бронирование не найдено")
        order = booking
        amount = booking.total_price
        description = f"Оплата тура по брони #{booking.id}"
    elif req.ticket_booking_id:
        # Продажа авиа/ЖД билетов на сайте отключена: билеты выдают турфирмы к оплаченной брони тура
        raise HTTPException(
            status_code=status.HTTP_410_GONE,
            detail="Продажа отдельных билетов отключена. Билеты выдаёт турфирма после оплаты тура.",
        )
    else:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Укажите bookingId")

    # Покупка только для зарегистрированных: гостевые заказы (без аккаунта) не оплачиваются.
    if order.user_id is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Войдите или зарегистрируйтесь, чтобы купить тур или билет",
        )
    # Оплатить заказ из чужого аккаунта нельзя (администратору можно).
    # Без токена оплату не блокируем: старая версия сайта не передаёт его в этот запрос,
    # а сам заказ создать без входа уже нельзя.
    if current_user is not None and current_user.role != "admin" and order.user_id != current_user.id:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Это не ваш заказ")

    if order.status in ("paid", "confirmed", "voucher_issued", "completed", "issued"):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Заказ уже оплачен")
    if booking is not None and not seats_available(booking):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Недостаточно свободных мест: осталось {booking.tour.seats_left}",
        )

    provider = get_payment_provider(req.payment_method)
    payment_id = f"PAY-{uuid.uuid4().hex[:8].upper()}"

    phone = req.customer_phone or order.customer_phone
    email = req.customer_email or order.customer_email
    name = req.customer_name or order.customer_name

    try:
        init_res = provider.initiate_payment(
            payment_id=payment_id,
            booking_id=order.id,
            amount=amount,
            description=description,
            customer_phone=phone,
            customer_email=email,
            customer_name=name,
            return_url=req.return_url,
        )
    except Exception as e:
        logger.warning("[xPayment] не удалось создать платёж для %s (%s): %s", order.id, req.payment_method, e)
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=_friendly_payment_error(str(e)),
        )

    payment = Payment(
        id=payment_id,
        booking_id=booking.id if booking else None,
        ticket_booking_id=ticket.id if ticket else None,
        user_id=order.user_id,
        amount=amount,
        currency="KZT",
        provider=provider.provider_name,
        payment_method=req.payment_method,
        status=init_res.status,
        external_transaction_id=init_res.external_transaction_id,
        payment_url=init_res.payment_url,
        qr_code_data=init_res.qr_code_data,
        qr_code_url=init_res.qr_code_url,
        customer_phone=phone,
        customer_email=email,
        customer_name=name,
        meta_data=init_res.raw_response,
    )
    db.add(payment)
    db.commit()
    db.refresh(payment)

    # qr_token из xPayment — ссылка, которая открывает оплату в Kaspi
    deeplink_url = payment.payment_url

    return PaymentInitiateResponse(
        paymentId=payment.id,
        bookingId=payment.booking_id,
        ticketBookingId=payment.ticket_booking_id,
        amount=payment.amount,
        currency=payment.currency,
        provider=payment.provider,
        status=payment.status,
        paymentUrl=payment.payment_url,
        deeplinkUrl=deeplink_url,
        qrCodeData=payment.qr_code_data,
        qrCodeUrl=payment.qr_code_url,
        createdAt=payment.created_at,
    )


@router.get("/{payment_id}", response_model=PaymentStatusResponse)
def get_payment_status(
    payment_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """Получение текущего статуса платежа."""
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")
    _guard_payment_access(db, payment, current_user)
    return _payment_to_status_response(payment)


@router.get("/booking/{booking_id}", response_model=List[PaymentStatusResponse])
def get_booking_payments(
    booking_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """История платежей по бронированию."""
    booking = db.query(Booking).filter(Booking.id == booking_id).first()
    if booking and current_user is not None and current_user.role != "admin":
        is_owner = bool(booking.user_id) and booking.user_id == current_user.id
        is_agency = bool(current_user.agency) and booking.agency_id == current_user.agency.id
        if not (is_owner or is_agency):
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Это не ваше бронирование")
    payments = db.query(Payment).filter(Payment.booking_id == booking_id).order_by(Payment.created_at.desc()).all()
    return [_payment_to_status_response(p) for p in payments]


@router.post("/{payment_id}/confirm", response_model=PaymentStatusResponse)
def confirm_payment(
    payment_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """
    Подтверждение платежа (для фронтенда / мобильного приложения после успешного скана Kaspi QR или редиректа).
    Переводит платеж в статус 'success' и бронирование в статус 'paid'.
    """
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")
    # Чужой платёж не подтверждаем (как в get/cancel). Без токена не блокируем:
    # старые версии приложения его не шлют, а id платежа — случайный.
    _guard_payment_access(db, payment, current_user)

    if payment.provider == "xpayment":
        # Kaspi через xPayment: НЕ верим клиенту на слово, а спрашиваем статус у xPayment.
        # Бронь станет "paid" только если платёж реально COMPLETED и сумма совпала.
        if payment.status != "success" and payment.external_transaction_id:
            try:
                data = XPaymentProvider().fetch_payment(payment.external_transaction_id)
            except XPaymentError as e:
                logger.warning("[xPayment] confirm: не удалось получить статус %s: %s", payment.id, e)
                data = None
            if data is not None:
                _apply_xpayment_status(db, payment, data)
                db.commit()
                db.refresh(payment)
        return _payment_to_status_response(payment)

    # Старые тестовые платежи (карта/Halyk/прямой Kaspi) больше не подтверждаем:
    # они не проверялись у банка, и бронь стала бы «оплаченной» без денег.
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail="Подтверждение доступно только для оплаты Kaspi через xPayment",
    )


@router.post("/xpayment/webhook")
async def xpayment_webhook(request: Request, db: Session = Depends(get_db)):
    """
    Вебхук от xPayment (Kaspi Pay). Вызывается на каждое событие платежа.
    Порядок строго по документации xPayment:
      1) берём СЫРОЕ тело запроса;
      2) проверяем подпись X-xPayment-Signature (HMAC-SHA256) — нет/неверно -> 401;
      3) защита от повторов по delivery_id (обрабатываем доставку один раз);
      4) читаем платёж через GET /v2/payments/{id} — статуса и суммы в теле события НЕТ;
      5) обновляем платёж и бронирование по статусу платежа.
    404 при чтении -> отвечаем 2xx (ничего не меняем); любая другая ошибка -> 500,
    тогда xPayment повторит доставку (всего 3 попытки).
    """
    raw = await request.body()
    signature = request.headers.get("X-xPayment-Signature")

    # 1-2. Подпись по сырому телу. Нет секрета или подпись не совпала -> 401.
    if not XPaymentProvider.verify_signature(raw, signature):
        return Response(status_code=401)

    # 3. Разбор тела
    try:
        event = json.loads(raw)
    except Exception:
        return Response(status_code=400)
    delivery_id = event.get("delivery_id")
    payment_ext_id = event.get("payment_id")
    if not delivery_id or not payment_ext_id:
        return Response(status_code=400)

    # Событие из другого окружения (песочница при боевом ключе и наоборот) — игнорируем
    expected_env = XPaymentProvider().expected_environment
    if event.get("environment") and event.get("environment") != expected_env:
        logger.warning(
            "[xPayment] вебхук из окружения %s, ожидали %s — пропущен",
            event.get("environment"), expected_env,
        )
        return Response(status_code=200)

    # Повтор доставки -> сразу 2xx, без повторной обработки и без второго GET
    already = (
        db.query(XPaymentWebhookDelivery)
        .filter(XPaymentWebhookDelivery.delivery_id == delivery_id)
        .first()
    )
    if already:
        return Response(status_code=200)

    # 4. Читаем платёж (источник истины о статусе)
    provider = XPaymentProvider()
    try:
        data = await run_in_threadpool(provider.fetch_payment, payment_ext_id)
    except XPaymentError as e:
        if e.status_code == 404:
            data = None  # платёж не найден (напр. тестовое событие) — просто 2xx
        else:
            return Response(status_code=500)  # сеть/5xx/неверный ключ -> повтор доставки

    # 5. Обновляем платёж и бронирование
    if data is not None:
        payment = (
            db.query(Payment)
            .filter(Payment.external_transaction_id == payment_ext_id)
            .first()
        )
        # запасной поиск по merchant_order_id (это наш внутренний payment.id)
        if payment is None and event.get("merchant_order_id"):
            payment = (
                db.query(Payment)
                .filter(Payment.id == event["merchant_order_id"])
                .first()
            )

        if payment:
            _apply_xpayment_status(db, payment, data)

    # Отмечаем доставку обработанной ТОЛЬКО после успешного чтения (200/404)
    db.add(
        XPaymentWebhookDelivery(
            delivery_id=delivery_id,
            payment_id=payment_ext_id,
            event=event.get("event"),
        )
    )
    db.commit()
    return Response(status_code=200)


@router.post("/{payment_id}/cancel", response_model=PaymentStatusResponse)
def cancel_payment(
    payment_id: str,
    current_user: Optional[User] = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    """
    Отмена неоплаченного платежа (клиент закрыл окно оплаты): QR/счёт
    отменяется и в xPayment, чтобы по нему уже нельзя было заплатить.
    Бронь остаётся ждать оплаты — можно оплатить заново.
    """
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")
    _guard_payment_access(db, payment, current_user)
    if payment.status not in ("pending", "processing"):
        return _payment_to_status_response(payment)

    if payment.provider == "xpayment" and payment.external_transaction_id:
        provider = XPaymentProvider()
        try:
            provider.cancel(payment.external_transaction_id, reason="Клиент отменил оплату на сайте")
        except XPaymentError as e:
            # Например, платёж уже оплачен/просрочен: берём актуальный статус из xPayment
            logger.warning("[xPayment] cancel %s: %s", payment.id, e)
        try:
            data = provider.fetch_payment(payment.external_transaction_id)
        except XPaymentError:
            data = None
        if data is not None:
            _apply_xpayment_status(db, payment, data)
            db.commit()
            db.refresh(payment)
            return _payment_to_status_response(payment)

    payment.status = "cancelled"
    payment.updated_at = datetime.now(timezone.utc)
    db.commit()
    db.refresh(payment)
    return _payment_to_status_response(payment)


@router.post("/{payment_id}/refund", response_model=PaymentRefundResponse)
def refund_payment(
    payment_id: str,
    req: PaymentRefundRequest,
    db: Session = Depends(get_db),
    _admin: User = Depends(get_current_admin),
):
    """
    Возврат денежных средств (Refund) по оплате через Kaspi Pay или Halyk E-Pay.
    Только для администратора: для Kaspi через xPayment это реальный возврат денег.
    """
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")

    if payment.status not in ("success", "partially_refunded"):
        raise HTTPException(
            status_code=400,
            detail=f"Невозможно оформить возврат для платежа со статусом '{payment.status}'",
        )

    # Сколько уже вернули (частичные возвраты копятся в meta_data.refunded_amount)
    meta = dict(payment.meta_data or {})
    already_refunded = int(meta.get("refunded_amount") or 0)
    remaining = payment.amount - already_refunded

    refund_amount = req.amount if req.amount is not None else remaining
    if refund_amount <= 0 or refund_amount > remaining:
        raise HTTPException(
            status_code=400,
            detail=f"Некорректная сумма возврата: {refund_amount} ₸ (доступно к возврату: {remaining} ₸)",
        )

    if payment.provider == "xpayment":
        # Реальный возврат через xPayment: деньги уходят клиенту в Kaspi
        if not payment.external_transaction_id:
            raise HTTPException(status_code=400, detail="У платежа нет id в xPayment")
        is_full_first_refund = already_refunded == 0 and refund_amount == payment.amount
        try:
            XPaymentProvider().refund(
                payment.external_transaction_id,
                amount=None if is_full_first_refund else refund_amount,
                reason=req.reason,
            )
        except XPaymentError as e:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=f"xPayment не принял возврат: {e}",
            )

    total_refunded = already_refunded + refund_amount
    meta["refunded_amount"] = total_refunded
    payment.meta_data = meta
    fully_refunded = total_refunded >= payment.amount
    payment.status = "refunded" if fully_refunded else "partially_refunded"
    payment.updated_at = datetime.now(timezone.utc)

    # Бронь/билет отменяются только при полном возврате
    if fully_refunded:
        _set_order_status(db, payment, "cancelled")

    db.commit()
    db.refresh(payment)

    return PaymentRefundResponse(
        paymentId=payment.id,
        bookingId=payment.booking_id,
        ticketBookingId=payment.ticket_booking_id,
        status=payment.status,
        refundedAmount=refund_amount,
        reason=req.reason,
        processedAt=datetime.now(timezone.utc),
    )
