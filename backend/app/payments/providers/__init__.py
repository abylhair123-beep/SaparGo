from typing import Dict
from app.payments.providers.base import BasePaymentProvider
from app.payments.providers.card import CardPaymentProvider
from app.payments.providers.halyk import HalykPaymentProvider
from app.payments.providers.kaspi import KaspiPaymentProvider
from app.payments.providers.xpayment import XPaymentProvider

# Приём Kaspi Pay идёт через xpayment.kz (посредник к кассиру Kaspi Pay).
# "link" — QR-ссылка, "invoice" — счёт на телефон.
# Песочница/бой выбираются ключом xapi_…/xapi_test_… в backend/.env, а не кодом.
_xpayment_link = XPaymentProvider(mode="link")
_xpayment_invoice = XPaymentProvider(mode="invoice")

_PROVIDERS: Dict[str, BasePaymentProvider] = {
    # Kaspi Pay через xPayment — QR-ссылка (способ по умолчанию для "Kaspi Pay")
    "kaspi": _xpayment_link,
    "kaspi pay": _xpayment_link,
    "kaspi qr": _xpayment_link,
    "xpayment": _xpayment_link,
    "qr": _xpayment_link,
    # Kaspi Pay через xPayment — счёт на телефон (нужен номер телефона клиента)
    "kaspi invoice": _xpayment_invoice,
    "kaspi счёт": _xpayment_invoice,
    "счёт": _xpayment_invoice,
    "invoice": _xpayment_invoice,
    "xpayment invoice": _xpayment_invoice,
    # Прямой провайдер Kaspi (старый, нерабочий без договора) — оставлен на случай отката
    "kaspi-direct": KaspiPaymentProvider(),
    # Другие провайдеры
    "card": CardPaymentProvider(),
    "карта": CardPaymentProvider(),
    "halyk": HalykPaymentProvider(),
    "halyk bank": HalykPaymentProvider(),
    "halyk epay": HalykPaymentProvider(),
    "epay": HalykPaymentProvider(),
}


def get_payment_provider(method_name: str) -> BasePaymentProvider:
    key = (method_name or "kaspi").lower().strip()
    return _PROVIDERS.get(key, _PROVIDERS["kaspi"])
