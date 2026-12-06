from datetime import datetime, timezone
from typing import Optional, Tuple

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.database import get_db
from app.promo.models import PromoCode
from app.promo.schemas import PromoValidateRequest, PromoValidateResponse

router = APIRouter(prefix="/promo", tags=["Промокоды"])


def find_valid_promo(db: Session, raw_code: str) -> Tuple[Optional[PromoCode], str]:
    """Ищет действующий промокод. Возвращает (промокод | None, сообщение об ошибке)."""
    code = (raw_code or "").strip().upper()
    if not code:
        return None, "Введите промокод"
    promo = db.query(PromoCode).filter(PromoCode.code == code).first()
    if not promo or not promo.is_active:
        return None, "Промокод не найден или больше не действует"
    if promo.expires_at is not None:
        expires = promo.expires_at
        if expires.tzinfo is None:
            expires = expires.replace(tzinfo=timezone.utc)
        if expires < datetime.now(timezone.utc):
            return None, "Срок действия промокода истёк"
    return promo, ""


@router.post("/validate", response_model=PromoValidateResponse)
def validate_promo(payload: PromoValidateRequest, db: Session = Depends(get_db)):
    """Проверяет промокод и считает скидку для указанной суммы."""
    code = payload.code.strip().upper()
    amount = payload.amount

    def fail(message: str) -> PromoValidateResponse:
        return PromoValidateResponse(
            valid=False, code=code, discountPercent=0, discountAmount=0,
            finalAmount=amount, message=message,
        )

    promo, error = find_valid_promo(db, code)
    if promo is None:
        return fail(error)

    discount_amount = round(amount * promo.discount_percent / 100)
    final_amount = max(0, amount - discount_amount)
    return PromoValidateResponse(
        valid=True,
        code=code,
        discountPercent=promo.discount_percent,
        discountAmount=discount_amount,
        finalAmount=final_amount,
        message=f"Промокод применён: −{promo.discount_percent}%",
    )
