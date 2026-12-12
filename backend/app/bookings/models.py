from datetime import datetime, timezone
import uuid
from sqlalchemy import Boolean, Column, DateTime, ForeignKey, Integer, String, Text
from sqlalchemy.orm import relationship

from app.database import Base


class Booking(Base):
    __tablename__ = "bookings"

    id = Column(String(50), primary_key=True, default=lambda: f"BK-{uuid.uuid4().hex[:8].upper()}")
    tour_id = Column(String(100), ForeignKey("tours.id", ondelete="CASCADE"), nullable=False)
    agency_id = Column(String(50), ForeignKey("agencies.id", ondelete="CASCADE"), nullable=False)
    user_id = Column(String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True)

    customer_name = Column(String(255), nullable=False)
    customer_phone = Column(String(50), nullable=False)
    customer_email = Column(String(255), nullable=False)

    guests_count = Column(Integer, default=1, nullable=False)
    payment_method = Column(String(50), default="Kaspi Pay", nullable=False)

    tour_price = Column(Integer, nullable=False)
    service_fee = Column(Integer, default=9800, nullable=False)
    total_price = Column(Integer, nullable=False)

    status = Column(String(30), default="paid", nullable=False)  # "pending", "confirmed", "paid", "cancelled"
    internal_notes = Column(Text, nullable=True)
    referral_code = Column(String(50), nullable=True, index=True)
    referral_reward = Column(Integer, default=0, nullable=False)
    referral_partner_id = Column(String(36), ForeignKey("referral_partners.id", ondelete="SET NULL"), nullable=True)
    # Вознаграждение блогеру начисляется только после подтверждённой оплаты брони
    referral_credited = Column(Boolean, default=False, nullable=False)
    # Скидки, уже учтённые в total_price (именно эта сумма уходит в Kaspi через xPayment)
    promo_code = Column(String(50), nullable=True)
    promo_discount = Column(Integer, default=0, nullable=False)
    referral_discount = Column(Integer, default=0, nullable=False)

    # Юридический комплаенс РК (Оферта, ПДН, Туркод)
    terms_accepted = Column(Boolean, default=True, nullable=False)
    terms_accepted_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)
    tour_code = Column(String(50), nullable=True)
    client_ip = Column(String(50), nullable=True)

    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)

    # Relationships
    tour = relationship("Tour", back_populates="bookings")
    agency_rel = relationship("Agency", back_populates="bookings")
    user = relationship("User", back_populates="bookings")
    payments = relationship("Payment", back_populates="booking", cascade="all, delete-orphan")
    referral_partner = relationship("ReferralPartner", back_populates="bookings")
    documents = relationship(
        "BookingDocument",
        back_populates="booking",
        cascade="all, delete-orphan",
        order_by="BookingDocument.created_at",
    )


# Виды документов, которые турфирма выдаёт клиенту к оплаченной брони
BOOKING_DOCUMENT_KINDS = ("air_ticket", "train_ticket", "voucher", "insurance", "visa", "other")


class BookingDocument(Base):
    """Билет или другой документ, который турфирма выдала клиенту по оплаченной брони тура."""

    __tablename__ = "booking_documents"

    id = Column(String(50), primary_key=True, default=lambda: f"DOC-{uuid.uuid4().hex[:10].upper()}")
    booking_id = Column(String(50), ForeignKey("bookings.id", ondelete="CASCADE"), nullable=False, index=True)
    kind = Column(String(30), default="air_ticket", nullable=False)  # см. BOOKING_DOCUMENT_KINDS
    title = Column(String(255), nullable=True)            # «Алматы → Анталья, 12.01, KC-915»
    ticket_number = Column(String(100), nullable=True)    # номер билета / брони у перевозчика
    passenger_name = Column(String(255), nullable=True)
    file_url = Column(String(1000), nullable=True)        # загруженный PDF/фото или внешняя ссылка
    file_key = Column(String(500), nullable=True)         # ключ в хранилище, если файл загружен к нам
    created_by = Column(String(36), ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)

    booking = relationship("Booking", back_populates="documents")
