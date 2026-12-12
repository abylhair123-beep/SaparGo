from datetime import datetime
from typing import List, Optional
from pydantic import BaseModel, ConfigDict, Field, model_validator


class TicketFlightResponse(BaseModel):
    id: str
    transport_type: str
    carrier_name: str
    carrier_code: str
    flight_number: str
    departure_city: str
    arrival_city: str
    departure_airport: str
    arrival_airport: str
    departure_time: datetime
    arrival_time: datetime
    duration_minutes: int
    is_direct: bool
    stops_count: int
    baggage_included: bool
    baggage_weight_kg: int
    hand_luggage_kg: int
    seat_class: str
    price: int
    available_seats: int
    aircraft_or_train_model: Optional[str] = None
    provider: str
    is_active: bool
    fare_rules: Optional[str] = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class PassengerInfo(BaseModel):
    full_name: str = Field(..., min_length=3, max_length=255, description="ФИО как в документе")
    document_number: str = Field(..., min_length=4, max_length=50, description="ИИН / номер паспорта")
    birth_date: Optional[str] = Field(None, max_length=10, description="Дата рождения YYYY-MM-DD")


class TicketBookingCreate(BaseModel):
    flight_id: str = Field(..., description="ID рейса или поезда")
    customer_name: str = Field(..., description="ФИО пассажира")
    customer_phone: str = Field(..., description="Контактный номер телефона")
    customer_email: str = Field(..., description="Email для отправки электронного билета")
    document_number: str = Field(..., description="ИИН (для РК) или номер загранпаспорта")
    passengers_count: int = Field(1, ge=1, le=9, description="Количество пассажиров")
    payment_method: str = Field("Kaspi Pay", description="Kaspi Pay, Картой Visa/Mastercard, Halyk Bank")
    terms_accepted: bool = Field(True, description="Согласие с правилами перевозок и обработкой ПДН")
    passengers: Optional[List[PassengerInfo]] = Field(
        None, description="Данные каждого пассажира (обязательно, если пассажиров больше одного)"
    )


class TicketBookingResponse(BaseModel):
    id: str
    flight_id: str
    flight: Optional[TicketFlightResponse] = None
    customer_name: str
    customer_phone: str
    customer_email: str
    document_number: str
    passengers_count: int
    total_price: int
    payment_method: str
    status: str
    ticket_number: str
    seat_numbers: Optional[str] = None
    passengers: Optional[List[PassengerInfo]] = None
    ticket_file_url: Optional[str] = None
    issued_at: Optional[datetime] = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class TicketBookingAdminResponse(TicketBookingResponse):
    user_id: Optional[str] = None
    admin_note: Optional[str] = None
    payment_id: Optional[str] = None
    payment_status: Optional[str] = None


_TRANSPORT_TYPES = ("flight", "train")
_SEAT_CLASSES = ("economy", "comfort", "business", "first", "platzkart", "coupe", "sv", "talgo", "seated")


class TicketFlightCreate(BaseModel):
    """Рейс/поезд, который администратор выставляет на продажу."""
    transport_type: str = Field("flight", description="flight — авиа, train — ЖД")
    carrier_name: str = Field(..., min_length=2, max_length=100, description="Air Astana, SCAT, КТЖ ...")
    carrier_code: str = Field(..., min_length=1, max_length=10, description="KC, DV, IQ, KTZ")
    flight_number: str = Field(..., min_length=1, max_length=20, description="KC-853 / 001Т")
    departure_city: str = Field(..., min_length=2, max_length=100)
    arrival_city: str = Field(..., min_length=2, max_length=100)
    departure_airport: str = Field(..., min_length=2, max_length=100, description="ALA (Алматы) / вокзал Алматы-2")
    arrival_airport: str = Field(..., min_length=2, max_length=100)
    departure_time: datetime = Field(..., description="Местное время отправления, как в билете")
    arrival_time: datetime = Field(..., description="Местное время прибытия, как в билете")
    duration_minutes: Optional[int] = Field(None, ge=1, le=7 * 24 * 60, description="Если пусто — считается по времени")
    is_direct: bool = True
    stops_count: int = Field(0, ge=0, le=5)
    baggage_included: bool = True
    baggage_weight_kg: int = Field(20, ge=0, le=100)
    hand_luggage_kg: int = Field(8, ge=0, le=50)
    seat_class: str = Field("economy")
    price: int = Field(..., ge=100, le=50_000_000, description="Цена за 1 пассажира, ₸")
    available_seats: int = Field(..., ge=0, le=1000)
    aircraft_or_train_model: Optional[str] = Field(None, max_length=100)
    provider: str = Field("sapar_manual", max_length=50, description="Где куплены места: блок у перевозчика, консолидатор ...")
    fare_rules: Optional[str] = Field(None, max_length=4000, description="Условия возврата/обмена")
    is_active: bool = True

    @model_validator(mode="after")
    def _check(self):
        if self.transport_type not in _TRANSPORT_TYPES:
            raise ValueError("transport_type: flight или train")
        if self.seat_class not in _SEAT_CLASSES:
            raise ValueError(f"seat_class: одно из {', '.join(_SEAT_CLASSES)}")
        if self.arrival_time.replace(tzinfo=None) <= self.departure_time.replace(tzinfo=None) and not self.duration_minutes:
            raise ValueError("Время прибытия должно быть позже отправления (или укажите длительность в минутах)")
        if self.is_direct:
            self.stops_count = 0
        return self


class TicketFlightUpdate(BaseModel):
    """Частичное изменение рейса: передавайте только то, что меняется."""
    carrier_name: Optional[str] = Field(None, min_length=2, max_length=100)
    carrier_code: Optional[str] = Field(None, min_length=1, max_length=10)
    flight_number: Optional[str] = Field(None, min_length=1, max_length=20)
    departure_city: Optional[str] = Field(None, min_length=2, max_length=100)
    arrival_city: Optional[str] = Field(None, min_length=2, max_length=100)
    departure_airport: Optional[str] = Field(None, min_length=2, max_length=100)
    arrival_airport: Optional[str] = Field(None, min_length=2, max_length=100)
    departure_time: Optional[datetime] = None
    arrival_time: Optional[datetime] = None
    duration_minutes: Optional[int] = Field(None, ge=1, le=7 * 24 * 60)
    is_direct: Optional[bool] = None
    stops_count: Optional[int] = Field(None, ge=0, le=5)
    baggage_included: Optional[bool] = None
    baggage_weight_kg: Optional[int] = Field(None, ge=0, le=100)
    hand_luggage_kg: Optional[int] = Field(None, ge=0, le=50)
    seat_class: Optional[str] = None
    price: Optional[int] = Field(None, ge=100, le=50_000_000)
    available_seats: Optional[int] = Field(None, ge=0, le=1000)
    aircraft_or_train_model: Optional[str] = Field(None, max_length=100)
    provider: Optional[str] = Field(None, max_length=50)
    fare_rules: Optional[str] = Field(None, max_length=4000)
    is_active: Optional[bool] = None

    @model_validator(mode="after")
    def _check(self):
        if self.seat_class is not None and self.seat_class not in _SEAT_CLASSES:
            raise ValueError(f"seat_class: одно из {', '.join(_SEAT_CLASSES)}")
        return self


class TicketIssueRequest(BaseModel):
    """Выписка билета: администратор купил билет у перевозчика и вносит его данные."""
    ticket_number: str = Field(..., min_length=3, max_length=50, description="Номер электронного билета / заказа")
    seat_numbers: Optional[str] = Field(None, max_length=100, description="14A, 14B / вагон 5, места 12, 13")
    ticket_file_url: Optional[str] = Field(None, max_length=500, description="Ссылка на PDF билета")
    admin_note: Optional[str] = Field(None, max_length=2000)
    notify_customer: bool = Field(True, description="Отправить клиенту письмо с билетом")


class CityOption(BaseModel):
    city: str
    airport_code: str
    country: str
    is_popular: bool = False
