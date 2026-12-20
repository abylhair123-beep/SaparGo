from datetime import datetime, timezone
from typing import Optional, Tuple

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import text as sa_text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.database import get_db
from app.promo.models import PromoCode, PromoRedemption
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
    if promo.max_uses is not None and (promo.used_count or 0) >= promo.max_uses:
        return None, "Лимит использований промокода исчерпан"
    return promo, ""


def redeem_promo(db: Session, promo: PromoCode, user_id: str, booking_id: Optional[str] = None) -> None:
    """Атомарно «занимает» одно применение промокода за пользователем.

    Вызывается внутри транзакции создания брони, ДО итогового commit. Любое
    нарушение (повтор у того же пользователя или исчерпан лимит) поднимает
    HTTPException — вся транзакция (бронь + счётчик) откатится при закрытии сессии,
    поэтому частичного применения не остаётся. Гонку закрывают условный UPDATE
    счётчика и уникальный индекс (code, user_id)."""
    # Один раз на пользователя
    already = (
        db.query(PromoRedemption)
        .filter(PromoRedemption.code == promo.code, PromoRedemption.user_id == user_id)
        .first()
    )
    if already:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Вы уже использовали этот промокод")

    # Атомарный захват одного применения с учётом общего лимита
    result = db.execute(
        sa_text(
            "UPDATE promo_codes SET used_count = used_count + 1 "
            "WHERE code = :code AND (max_uses IS NULL OR used_count < max_uses)"
        ),
        {"code": promo.code},
    )
    if result.rowcount != 1:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Лимит использований промокода исчерпан")

    db.add(PromoRedemption(code=promo.code, user_id=user_id, booking_id=booking_id))
    try:
        db.flush()
    except IntegrityError:
        # Параллельный запрос того же пользователя успел раньше — повтор запрещён
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Вы уже использовали этот промокод")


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
