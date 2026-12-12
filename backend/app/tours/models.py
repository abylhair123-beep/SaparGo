from datetime import datetime, timezone
import uuid
from sqlalchemy import and_, or_
from sqlalchemy import Boolean, Column, DateTime, Float, ForeignKey, Integer, JSON, String, Text
from sqlalchemy.orm import relationship

from app.database import Base


class Tour(Base):
    __tablename__ = "tours"

    id = Column(String(100), primary_key=True, default=lambda: str(uuid.uuid4()))
    agency_id = Column(String(50), ForeignKey("agencies.id", ondelete="CASCADE"), nullable=False)
    agency_name = Column(String(255), nullable=False)
    agency_verified = Column(Boolean, default=False, nullable=False)
    destination = Column(String(255), index=True, nullable=False)
    title = Column(String(255), index=True, nullable=False)
    category = Column(String(100), index=True, default="Пляжный отдых", nullable=False)
    nights = Column(String(50), nullable=False)
    duration_nights = Column(Integer, default=7, nullable=True)
    dates = Column(String(100), nullable=False)
    meal = Column(String(100), nullable=False)
    meal_type = Column(String(50), default="AI", nullable=True)
    hotel_stars = Column(Integer, default=4, nullable=True)
    beach_line = Column(Integer, default=1, nullable=True)
    departure_city = Column(String(100), index=True, default="Алматы", nullable=False)
    meta = Column(String(255), nullable=False)
    rating = Column(Float, default=5.0, nullable=False)
    reviews_count = Column(Integer, default=0, nullable=False)
    price_from = Column(Integer, nullable=False)
    photo_color = Column(String(20), default="0xFF0E7C77", nullable=False)
    photo_url = Column(String(500), nullable=True)
    description = Column(Text, nullable=False)
    included = Column(JSON, default=list, nullable=False)
    is_active = Column(Boolean, default=True, nullable=False)
    is_promoted = Column(Boolean, default=False, nullable=False, index=True)
    promoted_until = Column(DateTime, nullable=True)
    promotion_tier = Column(String(30), nullable=True)  # "top", "vip", "boost"
    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc), nullable=False)

    # --- Маркетинг ---
    old_price = Column(Integer, nullable=True)                 # Цена до скидки (для зачёркивания)
    is_hot = Column(Boolean, default=False, nullable=False)    # «Горящий тур»
    hot_until = Column(DateTime, nullable=True)                # Дедлайн горящего предложения (для таймера)
    seats_left = Column(Integer, nullable=True)                # Осталось мест (null = не показываем)
    installment_months = Column(Integer, default=12, nullable=False)  # Рассрочка на N месяцев (0 = нет)

    # --- Вместимость и фильтры ---
    max_guests = Column(Integer, default=4, nullable=False)    # Максимум гостей на бронь
    children_allowed = Column(Boolean, default=True, nullable=False)  # Можно ли с детьми
    amenity_tags = Column(JSON, default=list, nullable=False)  # Теги удобств: all_inclusive, beach_first_line, ...

    # --- Карточка отеля (заполняет турагентство) ---
    # hotel_stars объявлена выше (общая для фильтра и карточки отеля)
    hotel_name = Column(String(255), nullable=True)
    hotel_description = Column(Text, nullable=True)
    hotel_photos = Column(JSON, default=list, nullable=False)  # Доп. фото отеля (URL)
    hotel_amenities = Column(JSON, default=dict, nullable=False)  # Удобства по категориям {"Для детей": [...], ...}
    # Структурированные секции отеля: пляж, бассейны, развлечения, рестораны/бары, дети.
    # Заполняет агентство, либо дополняет enrichment из контент-API отелей.
    hotel_details = Column(JSON, default=dict, nullable=False)

    # Relationships
    agency_rel = relationship("Agency", back_populates="tours")
    bookings = relationship("Booking", back_populates="tour", cascade="all, delete-orphan")
    reviews = relationship("Review", back_populates="tour", cascade="all, delete-orphan")
    favorites = relationship("Favorite", back_populates="tour", cascade="all, delete-orphan")


def tour_on_sale():
    """Условие «тур в продаже»: активен и места не закончились.
    Распроданные туры клиенты не видят в каталоге и поиске; турфирма видит их в кабинете."""
    return and_(Tour.is_active.is_(True), or_(Tour.seats_left.is_(None), Tour.seats_left > 0))
