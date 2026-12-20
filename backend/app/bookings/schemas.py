from datetime import datetime
from typing import List, Optional
from pydantic import BaseModel, Field


class BookingCreate(BaseModel):
    tour_id: str = Field(alias="tourId")
    customer_name: str = Field(alias="customerName")
    customer_phone: str = Field(alias="customerPhone")
    customer_email: str = Field(alias="customerEmail")
    guests_count: int = Field(default=1, ge=1, le=100, alias="guestsCount")
    payment_method: str = Field(default="Kaspi Pay", alias="paymentMethod")
    referral_code: Optional[str] = Field(default=None, alias="referralCode")
    promo_code: Optional[str] = Field(default=None, alias="promoCode")
    terms_accepted: bool = Field(default=True, alias="termsAccepted")

    model_config = {
        "populate_by_name": True,
    }


class BookingStatusUpdate(BaseModel):
    status: str  # "pending", "confirmed", "paid", "cancelled"


class BookingDocumentResponse(BaseModel):
    id: str
    kind: str
    title: Optional[str] = None
    ticket_number: Optional[str] = Field(default=None, alias="ticketNumber")
    passenger_name: Optional[str] = Field(default=None, alias="passengerName")
    file_url: Optional[str] = Field(default=None, alias="fileUrl")
    created_at: datetime = Field(alias="createdAt")

    model_config = {
        "populate_by_name": True,
        "from_attributes": True,
    }


class BookingResponse(BaseModel):
    id: str
    tour_id: str = Field(alias="tourId")
    agency_id: str = Field(alias="agencyId")
    customer_name: str = Field(alias="customerName")
    customer_phone: str = Field(alias="customerPhone")
    customer_email: str = Field(alias="customerEmail")
    guests_count: int = Field(alias="guestsCount")
    payment_method: str = Field(alias="paymentMethod")
    tour_price: int = Field(alias="tourPrice")
    service_fee: int = Field(alias="serviceFee")
    total_price: int = Field(alias="totalPrice")
    status: str
    internal_notes: Optional[str] = Field(default=None, alias="internalNotes")
    referral_code: Optional[str] = Field(default=None, alias="referralCode")
    referral_reward: Optional[int] = Field(default=0, alias="referralReward")
    promo_code: Optional[str] = Field(default=None, alias="promoCode")
    discount_amount: int = Field(default=0, alias="discountAmount")
    terms_accepted: bool = Field(default=True, alias="termsAccepted")
    tour_code: Optional[str] = Field(default=None, alias="tourCode")
    created_at: datetime = Field(alias="createdAt")
    # Чтобы в «Мои брони» и в кабинете турфирмы было видно название тура, а не его id
    tour_title: Optional[str] = Field(default=None, alias="tourTitle")
    tour_dates: Optional[str] = Field(default=None, alias="tourDates")
    agency_name: Optional[str] = Field(default=None, alias="agencyName")
    # Билеты и документы, которые турфирма выдала по этой брони
    documents: List[BookingDocumentResponse] = Field(default_factory=list)

    model_config = {
        "populate_by_name": True,
        "from_attributes": True,
    }
