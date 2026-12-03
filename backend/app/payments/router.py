from datetime import datetime, timezone
import json
import uuid
import logging
from typing import List, Optional
from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response, status
from fastapi.concurrency import run_in_threadpool
from sqlalchemy.orm import Session

from app.auth.models import User
from app.bookings.models import Booking
from app.core.config import settings
from app.database import get_db
from app.dependencies import get_current_admin, get_current_user_optional
from app.payments.models import Payment, XPaymentWebhookDelivery
from app.payments.providers import get_payment_provider
from app.payments.providers.halyk import HalykPaymentProvider
from app.payments.providers.kaspi import KaspiPaymentProvider
from app.payments.providers.xpayment import XPaymentError, XPaymentProvider
from app.payments.schemas import (
    HalykWebhookPayload,
    HalykWebhookResponse,
    KaspiWebhookPayload,
    KaspiWebhookResponse,
    PaymentInitiateRequest,
    PaymentInitiateResponse,
    PaymentRefundRequest,
    PaymentRefundResponse,
    PaymentStatusResponse,
)

router = APIRouter(prefix="/payments", tags=["Платежи (Kaspi Pay / Halyk Bank)"])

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
        booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
        if booking:
            booking.status = booking_status


def _payment_to_status_response(p: Payment) -> PaymentStatusResponse:
    return PaymentStatusResponse(
        paymentId=p.id,
        bookingId=p.booking_id,
        amount=p.amount,
        currency=p.currency,
        provider=p.provider,
        status=p.status,
        externalTransactionId=p.external_transaction_id,
        createdAt=p.created_at,
        updatedAt=p.updated_at,
    )


@router.get("/config-status", tags=["Платежи (Kaspi Pay / Halyk Bank)"])
def get_payment_config_status():
    """
    Возвращает текущее состояние интеграции с Kaspi Pay и Halyk Bank E-Pay.
    Показывает, работает ли платежная система в тестовом режиме или боевом API.
    """
    kaspi_provider = KaspiPaymentProvider()
    halyk_provider = HalykPaymentProvider()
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
        "kaspi": {
            "name": "Kaspi Pay (Kaspi QR / Удаленная оплата)",
            "isConfigured": kaspi_provider.is_configured,
            "isTestMode": kaspi_provider.is_test_mode,
            "merchantId": settings.kaspi_merchant_id if kaspi_provider.is_configured else "Не задан (активен Sandbox)",
            "apiUrl": settings.kaspi_api_url,
            "supportedMethods": ["Kaspi QR", "Kaspi Gold", "Kaspi Ред", "Рассрочка 0-0-12"],
            "activationHint": "Добавьте KASPI_API_KEY и KASPI_MERCHANT_ID в .env и установите KASPI_TEST_MODE=false",
        },
        "halyk": {
            "name": "Halyk Bank E-Pay (epay.halykbank.kz)",
            "isConfigured": halyk_provider.is_configured,
            "isTestMode": halyk_provider.is_test_mode,
            "clientId": settings.halyk_client_id if halyk_provider.is_configured else "Не задан (активен Sandbox)",
            "terminalId": settings.halyk_terminal_id or "Тестовый терминал",
            "apiUrl": settings.halyk_api_url,
            "supportedMethods": ["Visa", "MasterCard", "Apple Pay", "Google Pay", "Halyk QR", "Halyk Рассрочка"],
            "activationHint": "Добавьте HALYK_CLIENT_ID и HALYK_CLIENT_SECRET в .env и установите HALYK_TEST_MODE=false",
        },
        "compliance": {
            "publicOffer": "https://sapar.kz/legal/offer",
            "refundPolicy": "https://sapar.kz/legal/refund",
            "privacyPolicy": "https://sapar.kz/legal/privacy",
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
    Инициализация платежа (Kaspi Pay QR, банковская карта или Halyk Bank).
    Генерирует счет на оплату, Kaspi QR и ссылку на оплату.
    """
    booking = db.query(Booking).filter(Booking.id == req.booking_id).first()
    if not booking:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Бронирование не найдено",
        )

    provider = get_payment_provider(req.payment_method)
    payment_id = f"PAY-{uuid.uuid4().hex[:8].upper()}"

    phone = req.customer_phone or booking.customer_phone
    email = req.customer_email or booking.customer_email
    name = req.customer_name or booking.customer_name

    try:
        init_res = provider.initiate_payment(
            payment_id=payment_id,
            booking_id=booking.id,
            amount=booking.total_price,
            description=f"Оплата тура по брони #{booking.id}",
            customer_phone=phone,
            customer_email=email,
            customer_name=name,
            return_url=req.return_url,
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Ошибка платежного провайдера: {str(e)}",
        )

    payment = Payment(
        id=payment_id,
        booking_id=booking.id,
        user_id=current_user.id if current_user else booking.user_id,
        amount=booking.total_price,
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

    deeplink_url = None
    if payment.provider == "xpayment":
        # qr_token из xPayment — ссылка, которая открывает оплату в Kaspi
        deeplink_url = payment.payment_url
    elif payment.provider == "kaspi":
        deeplink_url = f"kaspi://pay?orderId={payment.id}&amount={payment.amount}"
    elif payment.provider == "halyk":
        deeplink_url = f"homebank://pay?invoice={payment.id}&amount={payment.amount}"

    return PaymentInitiateResponse(
        paymentId=payment.id,
        bookingId=payment.booking_id,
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
def get_payment_status(payment_id: str, db: Session = Depends(get_db)):
    """Получение текущего статуса платежа."""
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")
    return _payment_to_status_response(payment)


@router.get("/booking/{booking_id}", response_model=List[PaymentStatusResponse])
def get_booking_payments(booking_id: str, db: Session = Depends(get_db)):
    """История платежей по бронированию."""
    payments = db.query(Payment).filter(Payment.booking_id == booking_id).order_by(Payment.created_at.desc()).all()
    return [_payment_to_status_response(p) for p in payments]


@router.post("/{payment_id}/confirm", response_model=PaymentStatusResponse)
def confirm_payment(
    payment_id: str,
    db: Session = Depends(get_db),
):
    """
    Подтверждение платежа (для фронтенда / мобильного приложения после успешного скана Kaspi QR или редиректа).
    Переводит платеж в статус 'success' и бронирование в статус 'paid'.
    """
    payment = db.query(Payment).filter(Payment.id == payment_id).first()
    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")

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

    payment.status = "success"
    payment.updated_at = datetime.now(timezone.utc)

    # Обновляем статус бронирования
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
    if booking:
        booking.status = "paid"

    db.commit()
    db.refresh(payment)
    return _payment_to_status_response(payment)


@router.post("/kaspi/webhook", response_model=KaspiWebhookResponse)
def kaspi_webhook(
    payload: KaspiWebhookPayload,
    x_signature: Optional[str] = Header(None, alias="X-Signature"),
    db: Session = Depends(get_db),
):
    """
    Вебхук обратного вызова от Kaspi Pay.
    Kaspi Pay отправляет уведомление сюда при оплате покупателем через Kaspi QR / Kaspi Gold.
    """
    kaspi_provider = KaspiPaymentProvider()
    if not kaspi_provider.verify_webhook(payload.model_dump(), x_signature):
        raise HTTPException(status_code=401, detail="Неверная подпись вебхука Kaspi")

    # Ищем платеж по orderId или external_transaction_id
    payment = (
        db.query(Payment)
        .filter((Payment.id == payload.order_id) | (Payment.external_transaction_id == payload.transaction_id))
        .first()
    )

    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")

    if payload.status.lower() in ("paid", "success", "completed"):
        payment.status = "success"
        booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
        if booking:
            booking.status = "paid"
    elif payload.status.lower() in ("cancelled", "canceled", "failed"):
        payment.status = "failed"

    payment.updated_at = datetime.now(timezone.utc)
    db.commit()

    return KaspiWebhookResponse(
        result="ok",
        orderId=payment.id,
        status=payment.status,
    )


@router.post("/halyk/webhook", response_model=HalykWebhookResponse)
def halyk_webhook(
    payload: HalykWebhookPayload,
    x_signature: Optional[str] = Header(None, alias="X-Signature"),
    db: Session = Depends(get_db),
):
    """
    Вебхук обратного вызова от Halyk Bank E-Pay (epay.halykbank.kz).
    Вызывается банком при успешной оплате картой, Apple Pay / Google Pay или Halyk QR.
    """
    halyk_provider = HalykPaymentProvider()
    if not halyk_provider.verify_webhook(payload.model_dump(), x_signature):
        raise HTTPException(status_code=401, detail="Неверная HMAC-подпись вебхука Halyk E-Pay")

    # Ищем платеж по invoiceId или external_transaction_id
    payment = (
        db.query(Payment)
        .filter((Payment.id == payload.invoice_id) | (Payment.external_transaction_id == payload.reference))
        .first()
    )

    if not payment:
        raise HTTPException(status_code=404, detail="Платеж не найден")

    if payload.status.lower() in ("paid", "success", "completed", "confirmed"):
        payment.status = "success"
        booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
        if booking:
            booking.status = "paid"
    elif payload.status.lower() in ("cancelled", "canceled", "failed"):
        payment.status = "failed"

    payment.updated_at = datetime.now(timezone.utc)
    db.commit()

    return HalykWebhookResponse(
        result="ok",
        invoiceId=payment.id,
        status=payment.status,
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

    # Бронь отменяется только при полном возврате
    booking = db.query(Booking).filter(Booking.id == payment.booking_id).first()
    if booking and fully_refunded:
        booking.status = "cancelled"

    db.commit()
    db.refresh(payment)

    return PaymentRefundResponse(
        paymentId=payment.id,
        bookingId=payment.booking_id,
        status=payment.status,
        refundedAmount=refund_amount,
        reason=req.reason,
        processedAt=datetime.now(timezone.utc),
    )
