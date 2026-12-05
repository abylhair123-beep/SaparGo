"""
Приём оплаты Kaspi Pay через xpayment.kz (API v2).

xpayment.kz — посредник, который превращает кассира Kaspi Pay в обычный API
с вебхуками и песочницей. Песочница и бой выбираются ключом, а не кодом:
  - xapi_test_…  → песочница (без денег и без Kaspi);
  - xapi_…       → бой.

Поддерживаются два способа приёма оплаты (выбираются через mode при регистрации
провайдера в app/payments/providers/__init__.py):
  - mode="link"    → QR-ссылка (POST /v2/payments/link): клиент сканирует QR в Kaspi;
  - mode="invoice" → счёт на телефон (POST /v2/payments): клиенту приходит счёт в Kaspi.

Документация: https://xpayment.kz/docs
"""
import hashlib
import hmac
import logging
import uuid
from typing import Any, Dict, Optional

import httpx

from app.core.config import settings
from app.payments.providers.base import (
    BasePaymentProvider,
    PaymentInitiateResult,
    PaymentStatusResult,
)

logger = logging.getLogger("app")

# Статус платежа xPayment -> внутренний статус Payment.status
# Полный список статусов xPayment: CREATED, PENDING, WAITING_FOR_PAYER,
# QR_TOKEN_CREATED, COMPLETED, PARTIALLY_REFUNDED, REFUNDED, CANCELLED, EXPIRED, FAILED.
XPAYMENT_STATUS_MAP: Dict[str, str] = {
    "COMPLETED": "success",
    "PARTIALLY_REFUNDED": "partially_refunded",
    "REFUNDED": "refunded",
    "CANCELLED": "failed",
    "EXPIRED": "failed",
    "FAILED": "failed",
    "PENDING": "pending",
    "WAITING_FOR_PAYER": "pending",
    "QR_TOKEN_CREATED": "pending",
    "CREATED": "pending",
}


def normalize_kz_phone(phone: Optional[str]) -> Optional[str]:
    """Приводит номер к виду +77XXXXXXXXX (так его ждёт Kaspi/xPayment). None — если номер не похож на казахстанский."""
    digits = "".join(ch for ch in (phone or "") if ch.isdigit())
    if len(digits) == 11 and digits[0] in "78":
        digits = "7" + digits[1:]
    elif len(digits) == 10:
        digits = "7" + digits
    if len(digits) != 11 or not digits.startswith("7"):
        return None
    return "+" + digits


class XPaymentError(RuntimeError):
    """Ошибка обращения к xPayment. status_code=0 — сеть/таймаут (ответа нет)."""

    def __init__(self, status_code: int, message: str):
        self.status_code = status_code
        super().__init__(message)


class XPaymentProvider(BasePaymentProvider):
    provider_name = "xpayment"

    def __init__(self, mode: str = "link"):
        # "link" — QR-ссылка, "invoice" — счёт на телефон
        self.mode = mode

    # --- Конфигурация / режим ---
    @property
    def is_configured(self) -> bool:
        return bool(settings.xpayment_api_key)

    @property
    def is_test_mode(self) -> bool:
        key = settings.xpayment_api_key or ""
        return key.startswith("xapi_test_") or not self.is_configured

    @property
    def expected_environment(self) -> str:
        """Окружение из XPAYMENT_ENV: "live" (бой) или "sandbox" (песочница)."""
        env = (settings.xpayment_env or "sandbox").strip().lower()
        return "live" if env in ("live", "production", "prod") else "sandbox"

    def config_problem(self) -> Optional[str]:
        """
        Проверка настроек перед созданием платежа. None — всё в порядке,
        иначе понятный текст ошибки (без значения ключа).
        """
        if not self.is_configured:
            return "xPayment не настроен: задайте XPAYMENT_API_KEY в backend/.env"
        key = settings.xpayment_api_key or ""
        if not key.startswith("xapi_"):
            return "XPAYMENT_API_KEY должен начинаться с xapi_ (ключ API v2)"
        key_env = "sandbox" if self.is_test_mode else "live"
        if key_env != self.expected_environment:
            return (
                f"XPAYMENT_ENV={self.expected_environment}, а ключ от окружения {key_env}: "
                "для боя нужен ключ xapi_… (не xapi_test_…), для песочницы — xapi_test_…"
            )
        device = (settings.xpayment_device_name or "").strip()
        if key_env == "live" and (not device or device == "test"):
            return "На бою задайте XPAYMENT_DEVICE_NAME = имя боевой кассы из кабинета xpayment.kz"
        if key_env == "live" and not settings.xpayment_webhook_secret:
            return "На бою задайте XPAYMENT_WEBHOOK_SECRET (Secret вебхука из кабинета xpayment.kz)"
        return None

    @property
    def _base_url(self) -> str:
        return (settings.xpayment_base_url or "https://api.xpayment.kz").rstrip("/")

    def _headers(self, idempotency_key: Optional[str] = None) -> Dict[str, str]:
        headers = {
            "Authorization": f"Bearer {settings.xpayment_api_key or ''}",
            "Accept": "application/json",
        }
        if idempotency_key:
            headers["X-Idempotency-Key"] = idempotency_key
        return headers

    def _request(
        self,
        method: str,
        path: str,
        *,
        json_body: Optional[dict] = None,
        idempotency_key: Optional[str] = None,
    ) -> Dict[str, Any]:
        url = f"{self._base_url}{path}"
        try:
            with httpx.Client(timeout=10.0) as client:
                res = client.request(
                    method, url, json=json_body, headers=self._headers(idempotency_key)
                )
        except httpx.HTTPError as e:
            # Сеть/таймаут: ответа нет. Ключ в лог не попадает.
            raise XPaymentError(0, f"xPayment недоступен: {e}") from e

        if res.status_code >= 400:
            try:
                data = res.json()
            except Exception:
                data = {}
            code = data.get("error") or (res.text[:200] if res.text else "")
            raise XPaymentError(res.status_code, f"xPayment {res.status_code}: {code}")
        return res.json()

    # --- Создание платежа ---
    def initiate_payment(
        self,
        payment_id: str,
        booking_id: str,
        amount: int,
        description: str,
        customer_phone: Optional[str] = None,
        customer_email: Optional[str] = None,
        customer_name: Optional[str] = None,
        return_url: Optional[str] = None,
    ) -> PaymentInitiateResult:
        problem = self.config_problem()
        if problem:
            raise XPaymentError(0, problem)

        device_name = settings.xpayment_device_name or "test"
        merchant_order_id = payment_id  # наш внутренний id платежа (PAY-...)

        if self.mode == "invoice":
            customer_phone = normalize_kz_phone(customer_phone)
            if not customer_phone:
                raise XPaymentError(
                    0, "Для счёта в Kaspi нужен номер телефона в формате +7XXXXXXXXXX"
                )
            body: Dict[str, Any] = {
                "amount": amount,
                "device_name": device_name,
                "payer_phone": customer_phone,
                "merchant_order_id": merchant_order_id,
            }
            if description:
                body["comment"] = description[:255]
            # X-Idempotency-Key: защита от двойного счёта при повторном запросе
            data = self._request(
                "POST", "/v2/payments", json_body=body, idempotency_key=str(uuid.uuid4())
            )
            return PaymentInitiateResult(
                external_transaction_id=str(data.get("payment_id", "")),
                payment_url=None,
                qr_code_data=None,
                qr_code_url=None,
                status=XPAYMENT_STATUS_MAP.get(
                    str(data.get("status", "")).upper(), "pending"
                ),
                raw_response=data,
            )

        # mode == "link": QR-ссылка
        body = {
            "amount": amount,
            "device_name": device_name,
            "merchant_order_id": merchant_order_id,
        }
        data = self._request("POST", "/v2/payments/link", json_body=body)
        qr_token = data.get("qr_token")
        qr_image_url = (
            f"https://api.qrserver.com/v1/create-qr-code/?size=280x280&data={qr_token}"
            if qr_token
            else None
        )
        return PaymentInitiateResult(
            external_transaction_id=str(data.get("payment_id", "")),
            payment_url=qr_token,
            qr_code_data=qr_token,
            qr_code_url=qr_image_url,
            status=XPAYMENT_STATUS_MAP.get(str(data.get("status", "")).upper(), "pending"),
            raw_response=data,
        )

    # --- Чтение платежа (источник истины о статусе) ---
    def fetch_payment(self, external_id: str) -> Dict[str, Any]:
        """GET /v2/payments/{id}. Бросает XPaymentError с status_code (напр. 404)."""
        return self._request("GET", f"/v2/payments/{external_id}")

    def check_payment_status(self, external_id: str) -> PaymentStatusResult:
        try:
            data = self.fetch_payment(external_id)
        except XPaymentError as e:
            logger.warning("[xPayment] не удалось получить статус %s: %s", external_id, e)
            return PaymentStatusResult(
                status="pending",
                external_transaction_id=external_id,
                amount=0,
                raw_response={"error": str(e), "status_code": e.status_code},
            )
        raw_status = str(data.get("status", "")).upper()
        return PaymentStatusResult(
            status=XPAYMENT_STATUS_MAP.get(raw_status, raw_status.lower()),
            external_transaction_id=external_id,
            amount=int(data.get("amount") or 0),
            raw_response=data,
        )

    # --- Возврат ---
    def refund(
        self,
        external_id: str,
        amount: Optional[int] = None,
        reason: Optional[str] = None,
    ) -> Dict[str, Any]:
        """POST /v2/payments/{id}/refund. На бою это реальный возврат денег клиенту."""
        body: Dict[str, Any] = {}
        if amount is not None:
            body["amount"] = amount
        if reason:
            body["reason"] = reason
        return self._request(
            "POST", f"/v2/payments/{external_id}/refund", json_body=body or None
        )

    def cancel(self, external_id: str, reason: Optional[str] = None) -> Dict[str, Any]:
        """POST /v2/payments/{id}/cancel — отмена ещё не оплаченного платежа (QR или счёта)."""
        body = {"reason": reason[:255]} if reason else None
        return self._request("POST", f"/v2/payments/{external_id}/cancel", json_body=body)

    # --- Подпись вебхука ---
    @staticmethod
    def verify_signature(raw_body: bytes, signature: Optional[str]) -> bool:
        """
        X-xPayment-Signature = HMAC-SHA256 от СЫРОГО тела запроса с секретом,
        hex в нижнем регистре, без префикса. Сравнение в постоянном времени.
        """
        secret = settings.xpayment_webhook_secret or ""
        if not secret or not signature:
            return False
        expected = hmac.new(secret.encode(), raw_body, hashlib.sha256).hexdigest()
        return hmac.compare_digest(expected, signature.strip())

    def verify_webhook(self, payload: dict, signature: Optional[str] = None) -> bool:
        # Базовый интерфейс принимает уже разобранный dict, но подпись xPayment
        # считается по сырому телу — используйте verify_signature() в обработчике.
        return False
