from datetime import datetime, timezone
from sqlalchemy import Boolean, Column, DateTime, Integer, String, UniqueConstraint

from app.database import Base


class PromoCode(Base):
    __tablename__ = "promo_codes"

    code = Column(String(50), primary_key=True)  # Хранится в верхнем регистре
    discount_percent = Column(Integer, default=0, nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)
    expires_at = Column(DateTime, nullable=True)
    description = Column(String(255), nullable=True)
    # Лимит применений: None — без ограничения. used_count растёт атомарно при
    # применении кода в брони (см. app/promo/router.redeem_promo).
    max_uses = Column(Integer, nullable=True)
    used_count = Column(Integer, default=0, nullable=False)
    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)


class PromoRedemption(Base):
    """Факт применения промокода конкретным пользователем — один раз на человека.
    Уникальный индекс (code, user_id) не даёт применить код повторно даже при гонке."""

    __tablename__ = "promo_redemptions"
    __table_args__ = (UniqueConstraint("code", "user_id", name="uq_promo_user"),)

    id = Column(Integer, primary_key=True, autoincrement=True)
    code = Column(String(50), nullable=False, index=True)
    user_id = Column(String(36), nullable=False, index=True)
    booking_id = Column(String(50), nullable=True)
    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)
