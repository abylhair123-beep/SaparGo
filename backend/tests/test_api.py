import uuid as uuid_mod

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.audit import mask_card_number, mask_email, mask_phone
from app.core.totp import (
    generate_backup_codes,
    generate_totp_secret,
    get_totp_code,
    get_totp_uri,
    verify_totp_code,
)
from app.database import Base, get_db
from app.main import app
from app.seed import seed_data

# In-memory SQLite database for tests
SQLALCHEMY_DATABASE_URL = "sqlite:///:memory:"

engine = create_engine(
    SQLALCHEMY_DATABASE_URL,
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


@pytest.fixture(scope="session", autouse=True)
def setup_database():
    from app.core.cache import cache
    cache.delete_pattern("sapar:cache:tours:*")
    Base.metadata.create_all(bind=engine)
    db = TestingSessionLocal()
    seed_data(db)
    db.close()
    # Покупать туры и билеты могут только зарегистрированные пользователи:
    # по умолчанию тесты работают от имени обычного покупателя.
    res = client.post("/api/v1/auth/register", json={
        "email": "buyer@test.kz", "password": "BuyerPass2026!", "fullName": "Покупатель Тестов",
        "phone": "+77019990000", "role": "client",
    })
    assert res.status_code == 201, res.text
    client.headers["Authorization"] = f"Bearer {res.json()['access_token']}"
    yield
    Base.metadata.drop_all(bind=engine)


@pytest.fixture(autouse=True)
def reset_rate_limiter():
    from app.core.limiter import limiter
    limiter.reset()
    yield
    limiter.reset()


def override_get_db():
    try:
        db = TestingSessionLocal()
        yield db
    finally:
        db.close()


app.dependency_overrides[get_db] = override_get_db

client = TestClient(app)


def test_health():
    res = client.get("/health")
    assert res.status_code == 200
    assert res.json()["status"] == "ok"


def test_get_categories():
    res = client.get("/api/v1/tours/categories")
    assert res.status_code == 200
    data = res.json()
    assert len(data) >= 5
    category_names = [c["name"] for c in data]
    assert "Пляжный отдых" in category_names
    assert "Горы" in category_names


def test_get_tours():
    res = client.get("/api/v1/tours")
    assert res.status_code == 200
    tours = res.json()
    assert len(tours) >= 2
    tour_ids = [t["id"] for t in tours]
    assert "antalya-7n" in tour_ids
    assert "dubai-5n" in tour_ids


def test_filter_tours_by_category():
    res = client.get("/api/v1/tours?category=Горы")
    assert res.status_code == 200
    tours = res.json()
    assert len(tours) >= 1
    for t in tours:
        assert t["category"] == "Горы"


def test_filter_tours_by_stars_and_meal_and_beach():
    # 5 stars only
    res5 = client.get("/api/v1/tours?hotelStars=5")
    assert res5.status_code == 200
    tours5 = res5.json()
    assert len(tours5) >= 1
    for t in tours5:
        assert t["hotelStars"] >= 5

    # Beach line 1
    res_beach = client.get("/api/v1/tours?beachLine=1")
    assert res_beach.status_code == 200
    beach_tours = res_beach.json()
    assert len(beach_tours) >= 1
    for t in beach_tours:
        assert t["beachLine"] <= 1

    # Meal type AI
    res_meal = client.get("/api/v1/tours?mealType=AI")
    assert res_meal.status_code == 200
    ai_tours = res_meal.json()
    assert any("AI" in t["mealType"] or "вкл" in t["meal"].lower() for t in ai_tours)

    # Duration filter
    res_dur = client.get("/api/v1/tours?minDuration=6&maxDuration=8")
    assert res_dur.status_code == 200
    dur_tours = res_dur.json()
    assert len(dur_tours) >= 1
    for t in dur_tours:
        assert 6 <= t["durationNights"] <= 8


def test_get_tour_by_id():
    res = client.get("/api/v1/tours/antalya-7n")
    assert res.status_code == 200
    tour = res.json()
    assert tour["id"] == "antalya-7n"
    assert tour["agency"] == "Turan Travel"
    assert tour["priceFrom"] == 245000
    assert len(tour["included"]) == 4


def test_create_booking():
    booking_payload = {
        "tourId": "antalya-7n",
        "customerName": "Айгерим Сериковна",
        "customerPhone": "+7 701 234 56 78",
        "customerEmail": "aigerim@mail.kz",
        "guestsCount": 2,
        "paymentMethod": "Kaspi Pay",
    }
    res = client.post("/api/v1/bookings", json=booking_payload)
    assert res.status_code == 201
    booking = res.json()
    assert booking["tourId"] == "antalya-7n"
    assert booking["guestsCount"] == 2
    assert booking["serviceFee"] == 9800
    assert booking["totalPrice"] == (245000 * 2) + 9800
    # Новая бронь ждёт оплаты; "paid" — только после подтверждённого платежа
    assert booking["status"] == "pending"


def test_auth_login():
    login_data = {
        "email": "admin@sapar.kz",
        "password": "Admin123!",
    }
    res = client.post("/api/v1/auth/login", json=login_data)
    assert res.status_code == 200
    token_data = res.json()
    assert "access_token" in token_data
    assert token_data["role"] == "admin"


def test_reviews():
    rev_payload = {
        "tourId": "antalya-7n",
        "authorName": "Нурлан",
        "rating": 5.0,
        "comment": "Отличный сервис и отель!",
    }
    res = client.post("/api/v1/reviews/tours/antalya-7n", json=rev_payload)
    assert res.status_code == 201

    res_list = client.get("/api/v1/reviews/tours/antalya-7n")
    assert res_list.status_code == 200
    reviews = res_list.json()
    assert any(r["authorName"] == "Нурлан" for r in reviews)


# --- Тесты платежной системы (только Kaspi Pay через xPayment) ---

def test_payment_config_status():
    res = client.get("/api/v1/payments/config-status")
    assert res.status_code == 200
    data = res.json()
    assert "xpayment" in data
    assert "compliance" in data
    # Заглушки карты/Halyk/прямого Kaspi убраны
    assert "kaspi" not in data
    assert "halyk" not in data
    assert "ready_for_bank_review" in data["compliance"]["status"]


class _FakeXPayment:
    """Подмена сетевых вызовов xPayment: тесты не ходят в интернет."""

    def __init__(self):
        self.payments = {}
        self.refunds = []

    def request(self, provider, method, path, *, json_body=None, idempotency_key=None):
        if method == "POST" and path == "/v2/payments" and json_body.get("payer_phone") == "+77770000000":
            from app.payments.providers.xpayment import XPaymentError
            raise XPaymentError(422, "xPayment 422: KASPI_CLIENT_NOT_FOUND")
        if method == "POST" and path in ("/v2/payments/link", "/v2/payments"):
            pid = "xp-" + uuid_mod.uuid4().hex[:12]
            self.payments[pid] = {
                "payment_id": pid,
                "status": "PENDING",
                "amount": json_body["amount"],
                "merchant_order_id": json_body.get("merchant_order_id"),
                "payer_phone": json_body.get("payer_phone"),
                "environment": "sandbox",
            }
            res = dict(self.payments[pid])
            if path == "/v2/payments/link":
                res["qr_token"] = f"https://pay.kaspi.kz/pay/{pid}"
            return res
        if method == "POST" and path.endswith("/cancel"):
            pid = path.split("/")[3]
            if self.payments[pid]["status"] != "PENDING":
                from app.payments.providers.xpayment import XPaymentError
                raise XPaymentError(409, "xPayment 409: NOT_PENDING")
            self.payments[pid]["status"] = "CANCELLED"
            return dict(self.payments[pid])
        if method == "POST" and path.endswith("/refund"):
            pid = path.split("/")[3]
            self.refunds.append((pid, json_body))
            self.payments[pid]["status"] = "REFUNDED"
            return {"refund_id": "rf-1", "status": "PENDING"}
        if method == "GET" and path.startswith("/v2/payments/"):
            pid = path.split("/")[3]
            if pid not in self.payments:
                from app.payments.providers.xpayment import XPaymentError
                raise XPaymentError(404, "xPayment 404: NOT_FOUND")
            return dict(self.payments[pid])
        raise AssertionError(f"неожиданный вызов xPayment: {method} {path}")


@pytest.fixture
def fake_xpayment(monkeypatch):
    from app.core.config import settings as s
    from app.payments.providers.xpayment import XPaymentProvider

    fake = _FakeXPayment()
    monkeypatch.setattr(s, "xpayment_env", "sandbox")
    monkeypatch.setattr(s, "xpayment_api_key", "xapi_test_unit")
    monkeypatch.setattr(s, "xpayment_device_name", "test")
    monkeypatch.setattr(
        XPaymentProvider, "_request", lambda self, *a, **kw: fake.request(self, *a, **kw)
    )
    return fake


def _admin_headers():
    res = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    assert res.status_code == 200
    return {"Authorization": f"Bearer {res.json()['access_token']}"}


def test_initiate_and_confirm_kaspi_payment(fake_xpayment):
    # 1. Создаем бронь
    booking_res = client.post("/api/v1/bookings", json={
        "tourId": "dubai-5n",
        "customerName": "Асет Муратов",
        "customerPhone": "+7 777 123 45 67",
        "customerEmail": "aset@gmail.com",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    assert booking_res.status_code == 201
    booking_id = booking_res.json()["id"]

    # 2. Инициируем оплату Kaspi Pay (через xPayment, QR-ссылка)
    pay_res = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id,
        "paymentMethod": "Kaspi Pay",
        "customerPhone": "+7 777 123 45 67",
        "customerName": "Асет Муратов",
    })
    assert pay_res.status_code == 201
    pay_data = pay_res.json()
    payment_id = pay_data["paymentId"]
    assert pay_data["bookingId"] == booking_id
    assert pay_data["provider"] == "xpayment"
    assert pay_data["paymentUrl"].startswith("https://pay.kaspi.kz/")
    assert pay_data["deeplinkUrl"] == pay_data["paymentUrl"]
    assert pay_data["qrCodeData"] is not None
    assert pay_data["status"] == "pending"
    ext_id = next(iter(fake_xpayment.payments))
    assert fake_xpayment.payments[ext_id]["merchant_order_id"] == payment_id

    # 3. Проверяем статус платежа
    status_res = client.get(f"/api/v1/payments/{payment_id}")
    assert status_res.status_code == 200
    assert status_res.json()["status"] == "pending"

    # 4. Клиент нажал «Я оплатил», но денег ещё нет -> бронь НЕ оплачена
    confirm_res = client.post(f"/api/v1/payments/{payment_id}/confirm")
    assert confirm_res.status_code == 200
    assert confirm_res.json()["status"] == "pending"
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] != "paid"

    # 5. Оплата прошла в Kaspi -> подтверждение проверяет статус в xPayment
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    confirm_res = client.post(f"/api/v1/payments/{payment_id}/confirm")
    assert confirm_res.status_code == 200
    assert confirm_res.json()["status"] == "success"

    # 6. Проверяем, что статус бронирования обновился на 'paid'
    check_booking = client.get(f"/api/v1/bookings/{booking_id}")
    assert check_booking.status_code == 200
    assert check_booking.json()["status"] == "paid"


def test_xpayment_confirm_amount_mismatch_not_paid(fake_xpayment):
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Тест Сумма",
        "customerPhone": "+7 701 000 00 01",
        "customerEmail": "sum@test.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    booking_id = b_res.json()["id"]
    payment_id = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id, "paymentMethod": "Kaspi Pay",
    }).json()["paymentId"]
    ext_id = next(iter(fake_xpayment.payments))
    fake_xpayment.payments[ext_id].update(status="COMPLETED", amount=1)
    res = client.post(f"/api/v1/payments/{payment_id}/confirm")
    assert res.json()["status"] == "pending"
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] != "paid"


def test_xpayment_config_problem_blocks_misconfigured_live(monkeypatch):
    from app.core.config import settings as s
    from app.payments.providers.xpayment import XPaymentProvider

    p = XPaymentProvider()
    # тестовый ключ при XPAYMENT_ENV=live
    monkeypatch.setattr(s, "xpayment_env", "live")
    monkeypatch.setattr(s, "xpayment_api_key", "xapi_test_unit")
    assert p.config_problem() is not None
    # боевой ключ, но касса "test"
    monkeypatch.setattr(s, "xpayment_api_key", "xapi_live_unit")
    monkeypatch.setattr(s, "xpayment_device_name", "test")
    monkeypatch.setattr(s, "xpayment_webhook_secret", "secret")
    assert "XPAYMENT_DEVICE_NAME" in p.config_problem()
    # боевой ключ без секрета вебхука
    monkeypatch.setattr(s, "xpayment_device_name", "sapar1")
    monkeypatch.setattr(s, "xpayment_webhook_secret", None)
    assert "XPAYMENT_WEBHOOK_SECRET" in p.config_problem()
    # всё задано правильно
    monkeypatch.setattr(s, "xpayment_webhook_secret", "secret")
    assert p.config_problem() is None
    assert p.is_test_mode is False


def test_kaspi_invoice_to_phone_and_cancel(fake_xpayment):
    # Счёт на номер Kaspi: номер нормализуется в +7XXXXXXXXXX, QR нет
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Счёт Клиент",
        "customerPhone": "8 (701) 234-56-78",
        "customerEmail": "invoice@test.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    booking_id = b_res.json()["id"]
    res = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id, "paymentMethod": "Kaspi invoice",
    })
    assert res.status_code == 201
    pay = res.json()
    assert pay["qrCodeData"] is None
    ext_id = next(iter(fake_xpayment.payments))
    assert fake_xpayment.payments[ext_id]["payer_phone"] == "+77012345678"

    # Клиент закрыл окно: платёж отменяется и в xPayment, бронь не оплачена
    c = client.post(f"/api/v1/payments/{pay['paymentId']}/cancel")
    assert c.status_code == 200
    assert c.json()["status"] == "failed"
    assert fake_xpayment.payments[ext_id]["status"] == "CANCELLED"
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] != "paid"


def test_kaspi_invoice_rejects_bad_phone(fake_xpayment):
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Плохой Номер",
        "customerPhone": "12345",
        "customerEmail": "badphone@test.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    res = client.post("/api/v1/payments/initiate", json={
        "bookingId": b_res.json()["id"], "paymentMethod": "Kaspi invoice",
    })
    assert res.status_code == 502
    assert fake_xpayment.payments == {}


def test_kaspi_invoice_unknown_number_friendly_error(fake_xpayment):
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Нет Kaspi",
        "customerPhone": "+7 777 000 00 00", "customerEmail": "nokaspi@test.kz",
        "guestsCount": 1, "paymentMethod": "Kaspi Pay",
    })
    res = client.post("/api/v1/payments/initiate", json={
        "bookingId": b_res.json()["id"], "paymentMethod": "Kaspi invoice",
    })
    assert res.status_code == 502
    assert "не зарегистрирован в Kaspi" in res.json()["detail"]


def test_tour_seats_taken_only_after_payment(fake_xpayment):
    from app.tours.models import Tour
    db = TestingSessionLocal()
    tour = db.query(Tour).filter(Tour.id == "antalya-7n").first()
    original_seats = tour.seats_left
    tour.seats_left = 2
    db.commit()
    db.close()

    def book():
        return client.post("/api/v1/bookings", json={
            "tourId": "antalya-7n", "customerName": "Места Тест",
            "customerPhone": "+7 701 111 22 33", "customerEmail": "seats@test.kz",
            "guestsCount": 2, "paymentMethod": "Kaspi Pay",
        })

    # Неоплаченные брони места не занимают
    b1 = book()
    assert b1.status_code == 201
    b2 = book()
    assert b2.status_code == 201

    pay = client.post("/api/v1/payments/initiate", json={"bookingId": b1.json()["id"]}).json()
    ext_id = next(iter(fake_xpayment.payments))
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{pay['paymentId']}/confirm").json()["status"] == "success"

    db = TestingSessionLocal()
    assert db.query(Tour).filter(Tour.id == "antalya-7n").first().seats_left == 0
    db.close()
    # Мест больше нет: новую бронь и оплату второй брони не принимаем
    assert book().status_code == 400
    assert client.post("/api/v1/payments/initiate", json={"bookingId": b2.json()["id"]}).status_code == 400

    # Полный возврат оплаченной брони (даже уже подтверждённой агентством) возвращает места
    from app.bookings.models import Booking
    db = TestingSessionLocal()
    db.query(Booking).filter(Booking.id == b1.json()["id"]).first().status = "confirmed"
    db.commit()
    db.close()
    r = client.post(f"/api/v1/payments/{pay['paymentId']}/refund", json={}, headers=_admin_headers())
    assert r.status_code == 200
    db = TestingSessionLocal()
    assert db.query(Tour).filter(Tour.id == "antalya-7n").first().seats_left == 2
    db.close()

    db = TestingSessionLocal()
    db.query(Tour).filter(Tour.id == "antalya-7n").first().seats_left = original_seats
    db.commit()
    db.close()


def test_test_tour_has_no_service_fee():
    from app.tours.models import Tour
    db = TestingSessionLocal()
    src = db.query(Tour).filter(Tour.id == "antalya-7n").first()
    t = Tour(id="test-payment-100", agency_id=src.agency_id)
    for col in Tour.__table__.columns:
        if col.name not in ("id",):
            setattr(t, col.name, getattr(src, col.name))
    t.id = "test-payment-100"
    t.price_from = 100
    t.seats_left = None
    db.add(t)
    db.commit()
    db.close()
    res = client.post("/api/v1/bookings", json={
        "tourId": "test-payment-100", "customerName": "Тест",
        "customerPhone": "+7 701 000 00 01", "customerEmail": "t@test.kz",
        "guestsCount": 1, "paymentMethod": "Kaspi Pay",
    })
    assert res.status_code == 201
    assert res.json()["totalPrice"] == 100

    # Убираем тестовый тур, чтобы он не попадал в каталог других тестов
    from app.bookings.models import Booking
    db = TestingSessionLocal()
    db.query(Booking).filter(Booking.tour_id == "test-payment-100").delete()
    db.query(Tour).filter(Tour.id == "test-payment-100").delete()
    db.commit()
    db.close()


def test_old_mock_webhooks_removed():
    # Вебхуки заглушек Kaspi-direct и Halyk убраны: через них можно было
    # пометить бронь оплаченной без денег.
    for path in ("/api/v1/payments/kaspi/webhook", "/api/v1/payments/halyk/webhook"):
        res = client.post(path, json={"orderId": "x", "invoiceId": "x", "status": "paid"})
        assert res.status_code in (404, 405)


@pytest.mark.parametrize("method", ["card", "Карта", "Halyk Bank", "kaspi-direct"])
def test_any_method_goes_through_xpayment(fake_xpayment, method):
    # Любой способ оплаты теперь идёт только через xPayment, а /confirm
    # не делает бронь оплаченной, пока xPayment не подтвердит платёж.
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Гульнар",
        "customerPhone": "+7 705 999 88 77",
        "customerEmail": "gulnar@mail.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    booking_id = b_res.json()["id"]
    pay_res = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id,
        "paymentMethod": method,
    })
    assert pay_res.status_code == 201
    assert pay_res.json()["provider"] == "xpayment"
    payment_id = pay_res.json()["paymentId"]
    assert client.post(f"/api/v1/payments/{payment_id}/confirm").json()["status"] != "success"
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] != "paid"


def test_payment_refund_flow(fake_xpayment):
    # 1. Создаем бронь и оплачиваем
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Айгерим",
        "customerPhone": "+7 777 555 44 33",
        "customerEmail": "aigerim@gmail.com",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    assert b_res.status_code == 201
    booking_id = b_res.json()["id"]

    pay_res = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id,
        "paymentMethod": "Kaspi Pay",
    })
    assert pay_res.status_code == 201
    payment_id = pay_res.json()["paymentId"]
    ext_id = next(iter(fake_xpayment.payments))

    # Оплата прошла в Kaspi, подтверждаем
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{payment_id}/confirm").json()["status"] == "success"

    reason = "Аннуляция тура за 15 дней до вылета (полный возврат)"
    # 2. Возврат без прав администратора запрещён
    anon = TestClient(app).post(f"/api/v1/payments/{payment_id}/refund", json={"reason": reason})
    assert anon.status_code == 401
    assert fake_xpayment.refunds == []

    # 3. Оформляем возврат (Refund) от администратора -> уходит в xPayment
    refund_res = client.post(
        f"/api/v1/payments/{payment_id}/refund",
        json={"reason": reason},
        headers=_admin_headers(),
    )
    assert refund_res.status_code == 200
    refund_data = refund_res.json()
    assert refund_data["status"] == "refunded"
    assert refund_data["paymentId"] == payment_id
    assert fake_xpayment.refunds == [(ext_id, {"reason": reason})]

    # 4. Проверяем статус бронирования — перешло в 'cancelled'
    b_check = client.get(f"/api/v1/bookings/{booking_id}")
    assert b_check.json()["status"] == "cancelled"


def test_payment_partial_refunds_until_fully_refunded(fake_xpayment):
    b_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Частичный Возврат",
        "customerPhone": "+7 777 555 00 11",
        "customerEmail": "partial@test.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
    })
    booking_id = b_res.json()["id"]
    pay = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id, "paymentMethod": "Kaspi Pay",
    }).json()
    payment_id, total = pay["paymentId"], pay["amount"]
    ext_id = next(iter(fake_xpayment.payments))
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{payment_id}/confirm").json()["status"] == "success"
    headers = _admin_headers()

    # 1. Частичный возврат: бронь не отменяется
    r1 = client.post(f"/api/v1/payments/{payment_id}/refund", json={"amount": 10000}, headers=headers)
    assert r1.status_code == 200
    assert r1.json()["status"] == "partially_refunded"
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] == "paid"

    # 2. Больше остатка вернуть нельзя
    too_much = client.post(f"/api/v1/payments/{payment_id}/refund", json={"amount": total}, headers=headers)
    assert too_much.status_code == 400

    # 3. Возврат остатка (без суммы) -> полный возврат, бронь отменена
    r2 = client.post(f"/api/v1/payments/{payment_id}/refund", json={}, headers=headers)
    assert r2.status_code == 200
    assert r2.json()["status"] == "refunded"
    assert r2.json()["refundedAmount"] == total - 10000
    assert [b["amount"] for _, b in fake_xpayment.refunds] == [10000, total - 10000]
    assert client.get(f"/api/v1/bookings/{booking_id}").json()["status"] == "cancelled"


def test_agency_stats():
    # Логинимся как менеджер агентства
    login_res = client.post("/api/v1/auth/login", json={
        "email": "turan@sapar.kz",
        "password": "Agency123!",
    })
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    res = client.get("/api/v1/agencies/me/stats", headers=headers)
    assert res.status_code == 200
    stats = res.json()
    assert "agencyName" in stats
    assert stats["agencyName"] == "Turan Travel"
    assert "activeToursCount" in stats
    assert "totalRevenueKzt" in stats


def test_favorites():
    # Логинимся клиентом
    login_res = client.post("/api/v1/auth/login", json={
        "email": "aigerim@mail.kz",
        "password": "User123!",
    })
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Добавляем тур в избранное
    fav_res = client.post("/api/v1/favorites/antalya-7n", headers=headers)
    assert fav_res.status_code == 201

    # 2. Проверяем наличие
    check_res = client.get("/api/v1/favorites/check/antalya-7n", headers=headers)
    assert check_res.status_code == 200
    assert check_res.json()["isFavorite"] is True

    # 3. Список избранного
    list_res = client.get("/api/v1/favorites", headers=headers)
    assert list_res.status_code == 200
    fav_tours = list_res.json()
    assert any(t["id"] == "antalya-7n" for t in fav_tours)

    # 4. Удаляем из избранного
    del_res = client.delete("/api/v1/favorites/antalya-7n", headers=headers)
    assert del_res.status_code == 200

    check_again = client.get("/api/v1/favorites/check/antalya-7n", headers=headers)
    assert check_again.json()["isFavorite"] is False


def test_health_extended():
    res = client.get("/health")
    assert res.status_code == 200
    data = res.json()
    assert data["status"] == "ok"
    assert "redis" in data
    assert "rate_limiting" in data
    assert "sentry" in data


def test_rate_limiting_enforcement():
    """Проверка срабатывания Rate Limiting (slowapi 5/minute) при серии запросов."""
    from app.core.limiter import limiter
    limiter.reset()

    # 5 запросов разрешены
    for _ in range(5):
        resp = client.post("/api/v1/auth/login", json={
            "email": "invalid@sapar.kz",
            "password": "wrongpassword",
        })
        # Возвращается 401 Unauthorized (логика бэкенда)
        assert resp.status_code in (401, 200)

    # 6-й запрос блокируется лимитером (429 Too Many Requests)
    exceeded_resp = client.post("/api/v1/auth/login", json={
        "email": "invalid@sapar.kz",
        "password": "wrongpassword",
    })
    assert exceeded_resp.status_code == 429
    limiter.reset()


def test_redis_cache_manager():
    """Проверка генерации ключей и отказоустойчивости менеджера кэша."""
    from app.core.cache import cache

    # Генерация детерминированных ключей
    key1 = cache.generate_key("tours", cat="Пляжный отдых", min_p=100000)
    key2 = cache.generate_key("tours", cat="Пляжный отдых", min_p=100000)
    key3 = cache.generate_key("tours", cat="Горы", min_p=100000)
    assert key1 == key2
    assert key1 != key3

    # Если Redis оффлайн, get/set/delete не должны вызывать исключений
    val = cache.get("non_existent_key")
    assert val is None
    cache.delete("non_existent_key")
    cache.delete_pattern("sapar:cache:tours:*")


def test_database_backup_module():
    """Проверка структуры и парсера параметров в scripts/backup_db.py."""
    from scripts.backup_db import parse_db_url
    params = parse_db_url("postgresql+psycopg2://testuser:testpass@db.sapar.kz:5432/sapardb")
    assert params["user"] == "testuser"
    assert params["password"] == "testpass"
    assert params["host"] == "db.sapar.kz"
    assert params["port"] == 5432
    assert params["dbname"] == "sapardb"


def test_booking_pdf_voucher_and_verification():
    """Тест генерации PDF-ваучера поездки и публичной верификации."""
    # 1. Создаем тестовое бронирование
    booking_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Айдар Сериков",
        "customerPhone": "+7 777 555 44 33",
        "customerEmail": "aidar@sapar.kz",
        "guestsCount": 2,
        "paymentMethod": "Kaspi Pay",
    })
    assert booking_res.status_code == 201
    booking_id = booking_res.json()["id"]

    # 2. Запрашиваем PDF-ваучер
    pdf_res = client.get(f"/api/v1/bookings/{booking_id}/voucher.pdf")
    assert pdf_res.status_code == 200
    assert pdf_res.headers["content-type"] == "application/pdf"
    assert pdf_res.content.startswith(b"%PDF")
    assert len(pdf_res.content) > 1000

    # 3. Проверяем QR-ссылку верификации
    verify_res = client.get(f"/api/v1/bookings/{booking_id}/verify")
    assert verify_res.status_code == 200
    data = verify_res.json()
    assert data["valid"] is True
    assert data["bookingId"] == booking_id
    assert data["customerName"] == "Айдар Сериков"
    assert "message" in data


def test_sms_authentication_flow():
    """Тест авторизации по номеру телефона через SMS и 4-значный OTP-код."""
    from app.core.cache import cache
    from app.auth.sms_service import normalize_phone
    test_phone = "+7 777 888 99 00"
    clean = normalize_phone(test_phone)
    cache.delete(f"sapar:sms_cooldown:{clean}")
    cache.delete(f"sapar:otp:{clean}")

    # 1. Запрос 4-значного OTP-кода
    send_res = client.post("/api/v1/auth/sms/send-otp", json={
        "phone": test_phone,
    })
    assert send_res.status_code == 200
    send_data = send_res.json()
    assert send_data["status"] == "ok"
    assert "expiresIn" in send_data
    otp_code = send_data.get("devCode")
    assert otp_code is not None
    assert len(str(otp_code)) == 4

    # 2. Проверка неверного кода (должен вернуть 400)
    invalid_verify = client.post("/api/v1/auth/sms/verify-otp", json={
        "phone": test_phone,
        "code": "0000",
    })
    assert invalid_verify.status_code == 400

    # 3. Проверка правильного кода (должен вернуть Token)
    verify_res = client.post("/api/v1/auth/sms/verify-otp", json={
        "phone": test_phone,
        "code": str(otp_code),
    })
    assert verify_res.status_code == 200
    token_data = verify_res.json()
    assert "access_token" in token_data
    assert token_data["token_type"] == "bearer"
    assert token_data["role"] == "client"

    # 4. Проверяем доступ к /me с полученным JWT-токеном
    me_res = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token_data['access_token']}"},
    )
    assert me_res.status_code == 200
    assert me_res.json()["phone"] == "+77778889900"


def test_agency_b2b_dashboard():
    """Тест B2B функционала агентства: аналитика, канбан броней, экспорт в Excel и пауза тура."""
    # 1. Авторизация менеджера турагентства Turan Travel
    login_res = client.post("/api/v1/auth/login", json={
        "email": "turan@sapar.kz",
        "password": "Agency123!",
    })
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # 2. Получение расширенной аналитики (выручка, 10% комиссия, средний чек, график)
    analytics_res = client.get("/api/v1/agencies/me/analytics?period=month", headers=headers)
    assert analytics_res.status_code == 200
    analytics = analytics_res.json()
    assert "totalRevenueKzt" in analytics
    assert "commissionKzt" in analytics
    assert "averageCheckKzt" in analytics
    assert "statusCounts" in analytics
    assert "salesChart" in analytics
    assert isinstance(analytics["salesChart"], list)
    assert len(analytics["salesChart"]) > 0

    # 3. Список заявок туристов (Канбан)
    bookings_res = client.get("/api/v1/agencies/me/bookings", headers=headers)
    assert bookings_res.status_code == 200
    bookings = bookings_res.json()
    assert isinstance(bookings, list)

    # 4. Выгрузка в Excel (XLSX)
    excel_res = client.get("/api/v1/agencies/me/bookings/export-xlsx", headers=headers)
    assert excel_res.status_code == 200
    assert "spreadsheetml.sheet" in excel_res.headers["content-type"]
    assert len(excel_res.content) > 1000

    # 5. Управление туром: быстрая пауза (снятие с продажи) и возобновление
    # Находим тур агентства
    tours_res = client.get("/api/v1/agencies/me/tours", headers=headers)
    assert tours_res.status_code == 200
    tours = tours_res.json()
    if tours:
        first_tour_id = tours[0]["id"]
        # Тогл активности
        toggle_res = client.patch(f"/api/v1/tours/{first_tour_id}/toggle-active", headers=headers)
        assert toggle_res.status_code == 200
        # Восстановление активности
        toggle_back = client.patch(f"/api/v1/tours/{first_tour_id}/toggle-active", headers=headers)
        assert toggle_back.status_code == 200


def test_role_based_access_control():
    """Тест четкого разграничения прав по ролям: клиент, агентство, админ."""
    # 1. Логин клиента (Айгерим)
    res_client = client.post("/api/v1/auth/login", json={"email": "aigerim@mail.kz", "password": "User123!"})
    token_client = res_client.json()["access_token"]
    headers_client = {"Authorization": f"Bearer {token_client}"}

    # Клиент НЕ имеет доступа к кабинету агентства
    res_forbidden = client.get("/api/v1/agencies/me/bookings", headers=headers_client)
    assert res_forbidden.status_code == 403

    # 2. Логин агентства (Turan Travel)
    res_agency = client.post("/api/v1/auth/login", json={"email": "turan@sapar.kz", "password": "Agency123!"})
    token_agency = res_agency.json()["access_token"]
    headers_agency = {"Authorization": f"Bearer {token_agency}"}

    # Агентство имеет доступ к своим заявкам
    res_agency_bookings = client.get("/api/v1/agencies/me/bookings", headers=headers_agency)
    assert res_agency_bookings.status_code == 200

    # 3. Логин админа
    res_admin = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    token_admin = res_admin.json()["access_token"]
    headers_admin = {"Authorization": f"Bearer {token_admin}"}

    # Админ имеет доступ ко всем бронированиям
    res_admin_bookings = client.get("/api/v1/bookings", headers=headers_admin)
    assert res_admin_bookings.status_code == 200


def test_email_verification_and_password_recovery():
    """Тест верификации email и сброса пароля."""
    # Регистрация нового туриста
    test_email = "newtourist@sapar.kz"
    reg_res = client.post("/api/v1/auth/register", json={
        "email": test_email,
        "password": "Password123!",
        "fullName": "Новый Турист",
        "phone": "+7 777 555 44 33",
        "role": "client",
    })
    assert reg_res.status_code == 201

    # 1. Отправка кода верификации Email
    send_res = client.post("/api/v1/auth/email/send-code", json={"email": test_email})
    assert send_res.status_code == 200
    code = send_res.json()["devCode"]

    # 2. Подтверждение Email
    verify_res = client.post("/api/v1/auth/email/verify-code", json={
        "email": test_email,
        "code": code,
    })
    assert verify_res.status_code == 200
    assert verify_res.json()["isEmailVerified"] is True

    # 3. Запрос восстановления пароля
    forgot_res = client.post("/api/v1/auth/forgot-password", json={"identifier": test_email})
    assert forgot_res.status_code == 200
    reset_code = forgot_res.json()["devCode"]

    # 4. Сброс пароля на новый
    new_password = "BrandNewPassword2026!"
    reset_res = client.post("/api/v1/auth/reset-password", json={
        "identifier": test_email,
        "code": reset_code,
        "newPassword": new_password,
    })
    assert reset_res.status_code == 200
    assert "access_token" in reset_res.json()

    # 5. Проверка логина с новым паролем
    relogin_res = client.post("/api/v1/auth/login", json={
        "email": test_email,
        "password": new_password,
    })
    assert relogin_res.status_code == 200
    assert relogin_res.json()["email"] == test_email


def test_referral_system_blogger_flow(fake_xpayment):
    """Тест реферальной программы для блогеров:
    - Автогенерация и кастомные ссылки/промокоды
    - Трекинг кликов и проверка валидности промокода
    - Оформление бронирования с реферальным кодом и начисление вознаграждения
    - Сводная статистика блогера и заявка на вывод средств (Payout)
    """
    # 1. Регистрация и логин блогера
    blogger_email = "blogger_travel@sapar.kz"
    reg_res = client.post("/api/v1/auth/register", json={
        "email": blogger_email,
        "password": "BloggerPassword2026!",
        "fullName": "Алихан Трэвел",
        "phone": "+77081112233",
        "role": "client",
    })
    assert reg_res.status_code == 201
    blogger_token = reg_res.json()["access_token"]
    blogger_headers = {"Authorization": f"Bearer {blogger_token}"}

    # 2. Получение списка кампаний (должна автосоздаться первая ссылка)
    me_res = client.get("/api/v1/referrals/me", headers=blogger_headers)
    assert me_res.status_code == 200
    campaigns = me_res.json()
    assert len(campaigns) >= 1
    initial_code = campaigns[0]["code"]
    assert "https://sapargo.kz/?ref=" in campaigns[0]["referralUrl"]

    # 3. Создание кастомной кампании
    custom_code = "ALIKHAN_INSTA"
    create_res = client.post("/api/v1/referrals/campaigns", headers=blogger_headers, json={
        "code": custom_code,
        "campaignName": "Instagram Stories 2026",
        "commissionRate": 3.0,
    })
    assert create_res.status_code == 201
    created_data = create_res.json()
    assert created_data["code"] == custom_code
    assert created_data["campaignName"] == "Instagram Stories 2026"

    # 4. Проверка публичного эндпоинта валидации промокода
    check_ok = client.get(f"/api/v1/referrals/check/{custom_code}")
    assert check_ok.status_code == 200
    assert check_ok.json()["valid"] is True
    assert check_ok.json()["bloggerName"] == "Алихан Трэвел"

    check_fail = client.get("/api/v1/referrals/check/FAKE_CODE_999")
    assert check_fail.status_code == 200
    assert check_fail.json()["valid"] is False

    # 5. Трекинг перехода по ссылке (клик)
    click_res = client.post("/api/v1/referrals/click", json={
        "code": custom_code,
        "tourId": "tour-charyn-1",
        "referrerUrl": "https://instagram.com",
    })
    assert click_res.status_code == 200
    assert click_res.json()["clicksCount"] >= 1

    # 6. Оформление бронирования тура с реферальным кодом
    # Сначала получим активный тур
    tours_res = client.get("/api/v1/tours")
    tour = tours_res.json()[0]
    tour_price = tour["priceFrom"]

    booking_res = client.post("/api/v1/bookings", json={
        "tourId": tour["id"],
        "customerName": "Серик Подписчик",
        "customerPhone": "+77079998877",
        "customerEmail": "subscriber@gmail.com",
        "guestsCount": 2,
        "paymentMethod": "Kaspi Pay",
        "referralCode": custom_code,
    })
    assert booking_res.status_code == 201
    booking_data = booking_res.json()
    assert booking_data["referralCode"] == custom_code
    expected_reward = int((tour_price * 2) * 0.03)
    assert booking_data["referralReward"] == expected_reward
    # Клиент получает скидку блогера (3% от стоимости тура) — она входит в сумму к оплате
    expected_discount = int(tour_price * 2 * 0.03 + 0.5)
    assert booking_data["discountAmount"] == expected_discount
    assert booking_data["totalPrice"] == tour_price * 2 + booking_data["serviceFee"] - expected_discount

    # 7. Пока бронь не оплачена — вознаграждение не начислено
    stats = client.get("/api/v1/referrals/stats", headers=blogger_headers).json()
    assert stats["totalBookings"] == 0
    assert stats["totalEarned"] == 0
    assert stats["balance"] == 0

    # 7.1 Оплата через xPayment: в Kaspi уходит сумма со скидкой
    pay = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_data["id"], "paymentMethod": "Kaspi Pay",
        "customerPhone": "+77079998877", "customerName": "Серик Подписчик",
    }).json()
    ext_id = next(pid for pid, p in fake_xpayment.payments.items() if p["merchant_order_id"] == pay["paymentId"])
    assert fake_xpayment.payments[ext_id]["amount"] == booking_data["totalPrice"]
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{pay['paymentId']}/confirm").json()["status"] == "success"
    # повторное подтверждение не начисляет второй раз
    client.post(f"/api/v1/payments/{pay['paymentId']}/confirm")

    stats_res = client.get("/api/v1/referrals/stats", headers=blogger_headers)
    assert stats_res.status_code == 200
    stats = stats_res.json()
    assert stats["totalClicks"] >= 1
    assert stats["totalBookings"] == 1
    assert stats["totalEarned"] == expected_reward
    assert stats["balance"] == expected_reward
    assert stats["conversionRate"] > 0
    assert len(stats["recentBookings"]) >= 1
    assert stats["recentBookings"][0]["customerName"] == "Серик Подписчик"

    # 8. Запрос на вывод средств блогером
    payout_res = client.post("/api/v1/referrals/payout", headers=blogger_headers, json={
        "amount": 1000,
        "paymentDetails": "Kaspi Gold +7 708 111 22 33",
    })
    assert payout_res.status_code == 200
    payout_data = payout_res.json()
    assert payout_data["status"] == "pending"
    assert payout_data["remainingBalance"] == stats["balance"] - 1000


def test_admin_financial_balance_and_records():
    """Тест финансового баланса и админ-панели:
    - Защита доступа (только admin)
    - Сводка приходов, расходов, чистой прибыли
    - Внесение рекламных поступлений и операционных затрат
    - Детализация по категориям и динамика
    """
    # 1. Попытка неавторизованного доступа и доступа клиентом
    unauth = TestClient(app).get("/api/v1/admin/finances/summary")
    assert unauth.status_code == 401

    client_login = client.post("/api/v1/auth/login", json={
        "email": "aigerim@mail.kz",
        "password": "User123!",
    })
    client_token = client_login.json()["access_token"]
    forbidden = client.get("/api/v1/admin/finances/summary", headers={"Authorization": f"Bearer {client_token}"})
    assert forbidden.status_code == 403

    # 2. Логин администратора
    admin_login = client.post("/api/v1/auth/login", json={
        "email": "admin@sapar.kz",
        "password": "Admin123!",
    })
    assert admin_login.status_code == 200
    admin_token = admin_login.json()["access_token"]
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    # 3. Получение сводного отчёта
    summary_res = client.get("/api/v1/admin/finances/summary?period=all", headers=admin_headers)
    assert summary_res.status_code == 200
    summary = summary_res.json()
    assert "totalIncome" in summary
    assert "totalExpense" in summary
    assert "netProfit" in summary
    assert summary["netProfit"] == summary["totalIncome"] - summary["totalExpense"]
    assert "incomeBreakdown" in summary
    assert "expenseBreakdown" in summary
    assert "chartPoints" in summary
    assert "recentTransactions" in summary

    # 4. Добавление записи дохода от рекламы
    initial_income = summary["totalIncome"]
    ad_res = client.post("/api/v1/admin/finances/records", headers=admin_headers, json={
        "type": "income",
        "category": "advertising",
        "amount": 250000,
        "title": "Спонсорский баннер: Отель Rixos Borovoe",
        "description": "Рекламный блок на главном экране",
        "referenceId": "AD-BOROVOE-01",
    })
    assert ad_res.status_code == 201
    assert ad_res.json()["amount"] == 250000

    # 5. Проверка обновления сводки после внесения дохода
    updated_summary = client.get("/api/v1/admin/finances/summary", headers=admin_headers).json()
    assert updated_summary["totalIncome"] == initial_income + 250000


def test_tour_promotion_ranking_and_accounting():
    """Тест системы рекламы туров:
    - Покупка продвижения тура агентством
    - Флаг isPromoted и ранжирование выше обычных туров
    - Фиксация оплаты рекламы в финансовом отчёте
    - Отключение продвижения
    """
    # 1. Логин турагентства Turan Travel
    agency_login = client.post("/api/v1/auth/login", json={
        "email": "turan@sapar.kz",
        "password": "Agency123!",
    })
    assert agency_login.status_code == 200
    agency_token = agency_login.json()["access_token"]
    agency_headers = {"Authorization": f"Bearer {agency_token}"}

    # Получаем тур агентства
    tours_res = client.get("/api/v1/tours?agencyId=agn-turan-travel")
    assert tours_res.status_code == 200
    tours = tours_res.json()
    assert len(tours) > 0
    target_tour = tours[-1]  # берём тур, который изначально не в самом топе
    tour_id = target_tour["id"]

    # 2. Покупка рекламного тарифа «Тур недели» (7 дней, 29 000 ₸)
    promote_res = client.post(f"/api/v1/tours/{tour_id}/promote", headers=agency_headers, json={
        "days": 7,
        "tier": "top",
        "paymentMethod": "Kaspi Pay",
    })
    assert promote_res.status_code == 200
    promote_data = promote_res.json()
    assert promote_data["isPromoted"] is True
    assert promote_data["promotionTier"] == "top"
    assert promote_data["amountPaid"] == 29000

    # 3. Проверка ранжирования: проплаченный тур поднимается на 1-е место в выдаче
    all_tours_res = client.get("/api/v1/tours")
    assert all_tours_res.status_code == 200
    all_tours = all_tours_res.json()
    assert all_tours[0]["id"] == tour_id
    assert all_tours[0]["isPromoted"] is True

    # 4. Проверка финансового отчёта админа: сумма 29 000 ₸ учтена в доходах от рекламы
    admin_login = client.post("/api/v1/auth/login", json={
        "email": "admin@sapar.kz",
        "password": "Admin123!",
    })
    admin_token = admin_login.json()["access_token"]
    finances = client.get("/api/v1/admin/finances/summary", headers={"Authorization": f"Bearer {admin_token}"}).json()
    ad_item = next((item for item in finances["incomeBreakdown"] if item["category"] == "advertising"), None)
    assert ad_item is not None
    assert ad_item["amount"] >= 29000

    # 5. Отмена/завершение продвижения
    cancel_res = client.delete(f"/api/v1/tours/{tour_id}/promote", headers=agency_headers)
    assert cancel_res.status_code == 204

    # Проверка, что флаг сбросился
    check_tour = client.get(f"/api/v1/tours/{tour_id}").json()
    assert check_tour["isPromoted"] is False


def test_crm_call_center_and_voip_system():
    """Тест системы обзвона клиентов и турфирм (мини-CRM + IP-телефония)."""
    # 1. Авторизация менеджера агентства (Turan Travel)
    login_res = client.post("/api/v1/auth/login", json={
        "email": "turan@sapar.kz",
        "password": "Agency123!",
    })
    assert login_res.status_code == 200
    token = login_res.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # 2. Получение умной очереди обзвона
    queue_res = client.get("/api/v1/crm/calls/queue", headers=headers)
    assert queue_res.status_code == 200
    queue = queue_res.json()
    assert len(queue) >= 1
    first_item = queue[0]
    assert "target_name" in first_item
    assert "target_phone" in first_item
    assert "priority" in first_item

    # 3. Фиксация ручного звонка менеджером (клиент подтвердил тур, но попросил перезвонить)
    call_payload = {
        "target_type": "customer",
        "target_name": "Бауржан Момышев",
        "target_phone": "+7 705 123 45 67",
        "direction": "outbound",
        "status": "callback_needed",
        "duration_seconds": 65,
        "notes": "Уточняет даты отпуска с супругой. Просил перезвонить завтра утром.",
        "telephony_provider": "manual",
    }
    create_res = client.post("/api/v1/crm/calls/logs", json=call_payload, headers=headers)
    assert create_res.status_code == 201
    call_log = create_res.json()
    call_id = call_log["id"]
    assert call_log["target_name"] == "Бауржан Момышев"
    assert call_log["status"] == "callback_needed"
    assert call_log["manager_name"] is not None

    # 4. Обновление статуса звонка после повторного разговора
    patch_res = client.patch(
        f"/api/v1/crm/calls/logs/{call_id}",
        json={
            "status": "successful",
            "notes": "Перезвонили. Клиент подтвердил тур и внёс оплату.",
            "duration_seconds": 140,
        },
        headers=headers,
    )
    assert patch_res.status_code == 200
    patched_call = patch_res.json()
    assert patched_call["status"] == "successful"
    assert patched_call["duration_seconds"] == 140

    # 5. Проверка истории звонков с фильтрацией
    logs_res = client.get("/api/v1/crm/calls/logs?status=successful", headers=headers)
    assert logs_res.status_code == 200
    logs = logs_res.json()
    assert any(log["id"] == call_id for log in logs)

    # 6. Проверка аналитики обзвона (статистика, % дозвона, средняя длительность)
    stats_res = client.get("/api/v1/crm/calls/stats", headers=headers)
    assert stats_res.status_code == 200
    stats = stats_res.json()
    assert stats["total_calls"] >= 1
    assert stats["successful_calls"] >= 1
    assert "answer_rate_pct" in stats
    assert "status_breakdown" in stats

    # 7. Тестовая симуляция автообзвона через IP-телефонию (click-to-call)
    sim_res = client.post(
        "/api/v1/crm/calls/simulate-voip",
        json={
            "target_phone": "+7 701 999 88 77",
            "target_name": "Кайрат Нуртас",
            "target_type": "customer",
            "simulated_outcome": "successful",
            "notes": "Автообзвон SIP: подтверждение трансфера в аэропорт.",
        },
        headers=headers,
    )
    assert sim_res.status_code == 200
    sim_call = sim_res.json()
    assert sim_call["telephony_provider"] == "voip_simulator"
    assert sim_call["recording_url"] is not None
    assert sim_call["duration_seconds"] > 0

    # 8. Приём вебхука от внешней IP-АТС (Mango / Zadarma / Asterisk)
    webhook_res = client.post(
        "/api/v1/crm/calls/webhook",
        json={
            "event": "call_ended",
            "external_call_id": "EXT-PBX-998822",
            "caller_phone": "+7 727 300 11 22",
            "callee_phone": "+7 777 555 12 34",
            "direction": "outbound",
            "status": "successful",
            "duration_seconds": 185,
            "recording_url": "https://storage.sapar.travel/recordings/ext-998822.mp3",
            "provider": "mango_telecom",
        },
    )
    assert webhook_res.status_code == 200
    webhook_data = webhook_res.json()
    assert webhook_data["status"] == "created"
    assert "call_id" in webhook_data


def test_tickets_search_and_booking_flow(fake_xpayment):
    """Тест модуля билетов: поиск авиа и ЖД рейсов, фильтры, бронирование и получение билетов."""
    # 1. Популярные города
    cities_res = client.get("/api/v1/tickets/cities")
    assert cities_res.status_code == 200
    cities = cities_res.json()
    assert len(cities) >= 5
    city_names = [c["city"] for c in cities]
    assert "Алматы" in city_names
    assert "Астана" in city_names

    # 2. Поиск всех билетов
    search_all = client.get("/api/v1/tickets/search")
    assert search_all.status_code == 200
    all_tickets = search_all.json()
    assert len(all_tickets) >= 5

    # 3. Фильтрация только по авиарейсам
    flights_res = client.get("/api/v1/tickets/search?transport_type=flight&departure_city=Алматы")
    assert flights_res.status_code == 200
    flights = flights_res.json()
    assert len(flights) >= 1
    for f in flights:
        assert f["transport_type"] == "flight"
        assert "Алматы" in f["departure_city"]

    # 4. Фильтрация только по поездам (ЖД)
    trains_res = client.get("/api/v1/tickets/search?transport_type=train")
    assert trains_res.status_code == 200
    trains = trains_res.json()
    assert len(trains) >= 1
    for t in trains:
        assert t["transport_type"] == "train"

    # 5. Оформление и покупка билета
    target_flight = flights[0]
    initial_seats = target_flight["available_seats"]

    book_res = client.post("/api/v1/tickets/book", json={
        "flight_id": target_flight["id"],
        "customer_name": "Касымхан Жандосов",
        "customer_phone": "+7 701 333 44 55",
        "customer_email": "kasymkhan@sapar.kz",
        "document_number": "990102300456",
        "passengers_count": 2,
        "payment_method": "Kaspi Pay",
        "passengers": [
            {"full_name": "Касымхан Жандосов", "document_number": "990102300456"},
            {"full_name": "Айгерим Жандосова", "document_number": "010203400567", "birth_date": "2001-02-03"},
        ],
    })
    assert book_res.status_code == 201
    booking = book_res.json()
    # Номер билета и места не выдумываются: их вносит администратор при выписке
    assert booking["ticket_number"] == ""
    assert booking["seat_numbers"] is None
    assert len(booking["passengers"]) == 2
    assert booking["customer_name"] == "Касымхан Жандосов"
    assert booking["passengers_count"] == 2
    assert booking["total_price"] == target_flight["price"] * 2
    assert "ticket_number" in booking
    assert "seat_numbers" in booking
    # Билет ждёт оплаты, места ещё не списаны
    assert booking["status"] == "pending"
    assert client.get(f"/api/v1/tickets/{target_flight['id']}").json()["available_seats"] == initial_seats

    # Оплата Kaspi через xPayment
    pay_res = client.post("/api/v1/payments/initiate", json={
        "ticketBookingId": booking["id"], "paymentMethod": "Kaspi Pay",
    })
    assert pay_res.status_code == 201
    pay = pay_res.json()
    assert pay["ticketBookingId"] == booking["id"]
    assert pay["bookingId"] is None
    assert pay["amount"] == booking["total_price"]
    assert pay["paymentUrl"]
    # Пока xPayment не подтвердил — не оплачено
    assert client.post(f"/api/v1/payments/{pay['paymentId']}/confirm").json()["status"] != "success"
    ext_id = next(iter(fake_xpayment.payments))
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{pay['paymentId']}/confirm").json()["status"] == "success"

    # Проверка списания мест после оплаты
    updated_flight_res = client.get(f"/api/v1/tickets/{target_flight['id']}")
    assert updated_flight_res.status_code == 200
    assert updated_flight_res.json()["available_seats"] == initial_seats - 2

    # 6. Получение списка моих купленных билетов
    my_tickets = client.get("/api/v1/tickets/bookings/me")
    assert my_tickets.status_code == 200
    user_bookings = my_tickets.json()
    assert any(b["id"] == booking["id"] and b["status"] == "paid" for b in user_bookings)

    # Повторно оплатить уже оплаченный билет нельзя
    again = client.post("/api/v1/payments/initiate", json={"ticketBookingId": booking["id"]})
    assert again.status_code == 400


def test_tickets_admin_listing_issue_and_refund(fake_xpayment):
    """Боевой сценарий: админ выставляет поезд, клиент покупает, админ выписывает билет, затем возврат."""
    from datetime import datetime as _dt, timedelta as _td
    from app.tickets.sales import kz_now

    admin = _admin_headers()
    dep = (kz_now() + _td(days=3)).replace(hour=21, minute=10, second=0, microsecond=0)
    arr = dep + _td(hours=13, minutes=5)
    body = {
        "transport_type": "train", "carrier_name": "КТЖ", "carrier_code": "KTZ", "flight_number": "002Т",
        "departure_city": "Шымкент", "arrival_city": "Туркестан",
        "departure_airport": "вокзал Шымкент", "arrival_airport": "вокзал Туркестан",
        "departure_time": dep.strftime("%Y-%m-%dT%H:%M"), "arrival_time": arr.strftime("%Y-%m-%dT%H:%M"),
        "seat_class": "coupe", "price": 9500, "available_seats": 4,
        "fare_rules": "Возврат по правилам КТЖ",
    }

    # Обычный покупатель не может выставлять рейсы и видеть чужие заказы
    assert client.post("/api/v1/tickets/admin/flights", json=body).status_code == 403
    assert client.get("/api/v1/tickets/admin/bookings").status_code == 403

    res = client.post("/api/v1/tickets/admin/flights", json=body, headers=admin)
    assert res.status_code == 201, res.text
    flight = res.json()
    assert flight["duration_minutes"] == 13 * 60 + 5
    assert flight["fare_rules"] == "Возврат по правилам КТЖ"

    # Ошибка во времени прибытия -> 422
    bad = dict(body, arrival_time=(dep - _td(hours=1)).strftime("%Y-%m-%dT%H:%M"))
    assert client.post("/api/v1/tickets/admin/flights", json=bad, headers=admin).status_code == 422

    # Поиск по дате находит рейс; новый город появился в списке городов
    found = client.get(f"/api/v1/tickets/search?transport_type=train&date={dep:%Y-%m-%d}&departure_city=Шымкент").json()
    assert any(f["id"] == flight["id"] for f in found)
    later = client.get(f"/api/v1/tickets/search?date={(dep + _td(days=8)):%Y-%m-%d}").json()
    assert all(f["id"] != flight["id"] for f in later)
    assert "Туркестан" in [c["city"] for c in client.get("/api/v1/tickets/cities").json()]

    # Без данных второго пассажира купить на двоих нельзя
    base = {"flight_id": flight["id"], "customer_name": "Ержан Сапаров", "customer_phone": "+77015550011",
            "customer_email": "erzhan@test.kz", "document_number": "880101300123"}
    assert client.post("/api/v1/tickets/book", json=dict(base, passengers_count=2)).status_code == 400

    booking = client.post("/api/v1/tickets/book", json=base).json()
    assert booking["status"] == "pending" and booking["ticket_number"] == ""
    assert booking["passengers"][0]["document_number"] == "880101300123"

    # Выписать неоплаченный нельзя
    issue = {"ticket_number": "70012345678901", "seat_numbers": "вагон 5, место 12",
             "ticket_file_url": "https://example.com/t.pdf"}
    assert client.post(f"/api/v1/tickets/admin/bookings/{booking['id']}/issue", json=issue, headers=admin).status_code == 400

    pay = client.post("/api/v1/payments/initiate", json={"ticketBookingId": booking["id"]}).json()
    ext_id = list(fake_xpayment.payments)[-1]
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    assert client.post(f"/api/v1/payments/{pay['paymentId']}/confirm").json()["status"] == "success"

    to_issue = client.get("/api/v1/tickets/admin/bookings?status=paid", headers=admin).json()
    row = next(b for b in to_issue if b["id"] == booking["id"])
    assert row["payment_id"] == pay["paymentId"] and row["payment_status"] == "success"
    assert client.get("/api/v1/tickets/admin/summary", headers=admin).json()["to_issue"] >= 1

    # Ссылка на билет только http(s)
    assert client.post(f"/api/v1/tickets/admin/bookings/{booking['id']}/issue",
                       json=dict(issue, ticket_file_url="ftp://x"), headers=admin).status_code == 400
    issued = client.post(f"/api/v1/tickets/admin/bookings/{booking['id']}/issue", json=issue, headers=admin)
    assert issued.status_code == 200, issued.text
    assert issued.json()["status"] == "issued"
    assert issued.json()["ticket_number"] == "70012345678901"

    # Повторное подтверждение оплаты не откатывает выписанный билет и не списывает места второй раз
    client.post(f"/api/v1/payments/{pay['paymentId']}/confirm")
    mine = client.get("/api/v1/tickets/bookings/me").json()
    me = next(b for b in mine if b["id"] == booking["id"])
    assert me["status"] == "issued" and me["seat_numbers"] == "вагон 5, место 12"
    assert me["ticket_file_url"] == "https://example.com/t.pdf"
    assert client.get(f"/api/v1/tickets/{flight['id']}").json()["available_seats"] == 3

    # Без входа чужие билеты не видны
    from fastapi.testclient import TestClient as _TC
    assert _TC(app).get("/api/v1/tickets/bookings/me?email=erzhan@test.kz").json() == []

    # Возврат денег -> билет отменён, место вернулось в продажу
    refund = client.post(f"/api/v1/payments/{pay['paymentId']}/refund", json={"reason": "тест"}, headers=admin)
    assert refund.status_code == 200, refund.text
    assert client.get(f"/api/v1/tickets/{flight['id']}").json()["available_seats"] == 4
    cancelled = client.get("/api/v1/tickets/admin/bookings?status=cancelled", headers=admin).json()
    assert any(b["id"] == booking["id"] for b in cancelled)

    # Снятый с продажи рейс не ищется и не покупается
    assert client.delete(f"/api/v1/tickets/admin/flights/{flight['id']}", headers=admin).json()["is_active"] is False
    assert all(f["id"] != flight["id"] for f in client.get("/api/v1/tickets/search").json())
    assert client.post("/api/v1/tickets/book", json=base).status_code == 404

    # Рейс, продажа на который уже закрылась, не показывается
    soon = dict(body, flight_number="004Т",
                departure_time=(kz_now() + _td(hours=1)).strftime("%Y-%m-%dT%H:%M"),
                arrival_time=(kz_now() + _td(hours=9)).strftime("%Y-%m-%dT%H:%M"))
    soon_id = client.post("/api/v1/tickets/admin/flights", json=soon, headers=admin).json()["id"]
    assert all(f["id"] != soon_id for f in client.get("/api/v1/tickets/search").json())
    assert client.post("/api/v1/tickets/book", json=dict(base, flight_id=soon_id)).status_code == 400

    # Правка рейса пересчитывает длительность
    patched = client.patch(f"/api/v1/tickets/admin/flights/{flight['id']}", headers=admin, json={
        "arrival_time": (arr + _td(hours=1)).strftime("%Y-%m-%dT%H:%M"), "price": 9900, "is_active": True})
    assert patched.status_code == 200
    assert patched.json()["duration_minutes"] == 14 * 60 + 5 and patched.json()["price"] == 9900

    # Страница панели открывается
    panel = client.get("/api/v1/tickets/admin/panel")
    assert panel.status_code == 200 and "Выписка билета" in panel.text


# ==================== ЭПИК 12: КИБЕРБЕЗОПАСНОСТЬ (2FA, XSS, AUDIT) ====================

def test_cybersecurity_totp_rfc6238():
    """Проверка генерации и верификации TOTP по RFC 6238."""
    secret = generate_totp_secret()
    assert len(secret) >= 26
    code = get_totp_code(secret)
    assert len(code) == 6
    assert code.isdigit()
    assert verify_totp_code(secret, code) is True

    wrong_code = "000000" if code != "000000" else "111111"
    assert verify_totp_code(secret, wrong_code) is False

    uri = get_totp_uri(secret, "admin@sapar.kz", "Sapar")
    assert uri.startswith("otpauth://totp/Sapar:admin%40sapar.kz?")
    assert f"secret={secret}" in uri


def test_cybersecurity_pii_masking():
    """Проверка маскирования персональных данных (PII)."""
    assert mask_email("abylhair.123@gmail.com") == "a***3@gmail.com"
    assert mask_phone("+7 777 123 4567") == "+7 *** *** 67"
    assert mask_card_number("4400 1234 5678 9012") == "**** **** **** 9012"


def test_cybersecurity_headers():
    """Проверка наличия стандартизированных OWASP HTTP заголовков безопасности."""
    res = client.get("/health")
    assert res.status_code == 200
    headers = res.headers
    assert "Strict-Transport-Security" in headers
    assert "X-Content-Type-Options" in headers
    assert headers["X-Content-Type-Options"] == "nosniff"
    assert "X-Frame-Options" in headers
    assert headers["X-Frame-Options"] == "DENY"
    assert "X-XSS-Protection" in headers
    assert "Content-Security-Policy" in headers


def test_cybersecurity_xss_sanitization():
    """Проверка нейтрализации XSS тегов в теле JSON-запросов."""
    payload = {
        "email": "xss_safe_user_test@sapar.kz",
        "password": "Password123!",
        "fullName": "Алихан <script>alert('XSS Attack')</script> Омаров",
        "phone": "+7 701 999 8877",
        "role": "client",
    }
    res = client.post("/api/v1/auth/register", json=payload)
    assert res.status_code == 201
    data = res.json()
    assert "<script>" not in data["full_name"]
    assert "alert('XSS Attack')" not in data["full_name"]
    assert "Алихан  Омаров" in data["full_name"]


def test_cybersecurity_2fa_full_lifecycle():
    """Полный цикл: логин -> 2FA setup -> verify -> login с 2FA -> disable."""
    # 1. Логин как админ
    login_res = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    assert login_res.status_code == 200
    token = login_res.json()["access_token"]
    auth_headers = {"Authorization": f"Bearer {token}"}

    # 2. Проверка статуса 2FA
    status_res = client.get("/api/v1/auth/2fa/status", headers=auth_headers)
    assert status_res.status_code == 200
    assert status_res.json()["is_2fa_enabled"] is False
    assert status_res.json()["is_required_for_role"] is True

    # 3. Настройка 2FA: генерация секрета и резервных кодов
    setup_res = client.post("/api/v1/auth/2fa/setup", headers=auth_headers)
    assert setup_res.status_code == 200
    setup_data = setup_res.json()
    totp_secret = setup_data["secret"]
    backup_codes = setup_data["backup_codes"]
    assert len(backup_codes) == 8

    # 4. Попытка подтверждения с неверным кодом
    bad_verify = client.post("/api/v1/auth/2fa/verify", json={"code": "000000"}, headers=auth_headers)
    assert bad_verify.status_code == 400

    # 5. Подтверждение с валидным TOTP кодом
    valid_code = get_totp_code(totp_secret)
    good_verify = client.post("/api/v1/auth/2fa/verify", json={"code": valid_code}, headers=auth_headers)
    assert good_verify.status_code == 200
    assert good_verify.json()["is_2fa_enabled"] is True

    # 6. Теперь логин требует 2FA!
    login_2fa_prompt = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    assert login_2fa_prompt.status_code == 200
    prompt_data = login_2fa_prompt.json()
    assert prompt_data["status"] == "2fa_required"
    temp_token = prompt_data["temp_token"]

    # 7. Попытка подтверждения входа неверным кодом
    bad_login_verify = client.post("/api/v1/auth/2fa/login-verify", json={"temp_token": temp_token, "code": "999999"})
    assert bad_login_verify.status_code == 400

    # 8. Успешный вход по TOTP коду
    current_code = get_totp_code(totp_secret)
    good_login_verify = client.post("/api/v1/auth/2fa/login-verify", json={"temp_token": temp_token, "code": current_code})
    assert good_login_verify.status_code == 200
    admin_new_token = good_login_verify.json()["access_token"]
    new_headers = {"Authorization": f"Bearer {admin_new_token}"}

    # 9. Проверка входа по резервному коду восстановления
    login_prompt_2 = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    temp_token_2 = login_prompt_2.json()["temp_token"]
    backup_code_to_use = backup_codes[0]
    backup_login = client.post("/api/v1/auth/2fa/login-verify", json={"temp_token": temp_token_2, "code": backup_code_to_use})
    assert backup_login.status_code == 200

    # Использованный резервный код нельзя применить второй раз
    login_prompt_3 = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    temp_token_3 = login_prompt_3.json()["temp_token"]
    reuse_backup = client.post("/api/v1/auth/2fa/login-verify", json={"temp_token": temp_token_3, "code": backup_code_to_use})
    assert reuse_backup.status_code == 400

    # 10. Отключение 2FA с проверкой пароля
    disable_res = client.post("/api/v1/auth/2fa/disable", json={"password": "Admin123!"}, headers=new_headers)
    assert disable_res.status_code == 200
    assert disable_res.json()["is_2fa_enabled"] is False

    # После отключения вход снова прямой
    direct_login = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    assert "access_token" in direct_login.json()


def test_cybersecurity_admin_audit_logs():
    """Проверка эндпоинта журнала аудита безопасности."""
    login_res = client.post("/api/v1/auth/login", json={"email": "admin@sapar.kz", "password": "Admin123!"})
    token = login_res.json()["access_token"]
    admin_headers = {"Authorization": f"Bearer {token}"}

    res = client.get("/api/v1/admin/audit-logs", headers=admin_headers)
    assert res.status_code == 200
    data = res.json()
    assert "items" in data
    assert data["total"] >= 1
    first_item = data["items"][0]
    assert "action" in first_item
    assert "createdAt" in first_item
    assert "status" in first_item


# ==================== ЭПИК 4: ПОЛНЫЙ НАБОР B2B-ЭНДПОИНТОВ ДЛЯ ТУРФИРМ ====================

def test_agency_b2b_portal_full_endpoints():
    """Тест полного набора B2B-эндпоинтов для десктоп-портала:
    - Профиль компании и реквизиты (GET/PUT /agencies/me/profile)
    - Управление каталогом туров (POST/PUT/DELETE /agencies/me/tours)
    - Управление бронированиями и статусами (PATCH /agencies/me/bookings/{id}/status)
    - Финансовый баланс, комиссия 10% и заявка на выплату (GET /agencies/me/finances, POST /agencies/me/payout-request)
    """
    # 1. Логин как менеджер турагентства
    login_res = client.post("/api/v1/auth/login", json={"email": "turan@sapar.kz", "password": "Agency123!"})
    assert login_res.status_code == 200
    token = login_res.json()["access_token"]
    agency_headers = {"Authorization": f"Bearer {token}"}

    # 2. Получение и обновление реквизитов агентства
    profile_res = client.get("/api/v1/agencies/me/profile", headers=agency_headers)
    assert profile_res.status_code == 200
    profile_data = profile_res.json()
    assert "id" in profile_data

    update_payload = {
        "binIin": "990102300456",
        "legalAddress": "г. Алматы, пр. Достык, 180, офис 401",
        "bankName": "Kaspi Bank",
        "bankIban": "KZ123456789012345678",
        "bankBic": "CASPKZKA",
        "contactPerson": "Арман Касымов",
        "phone": "+7 701 555 1234",
    }
    put_res = client.put("/api/v1/agencies/me/profile", json=update_payload, headers=agency_headers)
    assert put_res.status_code == 200
    updated_profile = put_res.json()
    assert updated_profile["binIin"] == "990102300456"
    assert updated_profile["bankIban"] == "KZ123456789012345678"

    # 3. Создание нового тура агентством
    new_tour_payload = {
        "title": "B2B Эксклюзив: Бодрум Премиум 5★",
        "destination": "Бодрум, Турция",
        "category": "beach",
        "nights": "8 ночей",
        "durationNights": 8,
        "dates": "15.07 - 23.07",
        "meal": "Ultra All Inclusive",
        "hotelStars": 5,
        "beachLine": 1,
        "departureCity": "Алматы",
        "priceFrom": 490000,
        "seatsLeft": 15,
        "description": "Эксклюзивный тур для семейного отдыха",
    }
    create_tour_res = client.post("/api/v1/agencies/me/tours", json=new_tour_payload, headers=agency_headers)
    assert create_tour_res.status_code == 201
    created_tour = create_tour_res.json()
    tour_id = created_tour["id"]
    assert created_tour["title"] == new_tour_payload["title"]
    assert created_tour["priceFrom"] == 490000

    # 4. Редактирование тура
    edit_tour_res = client.put(f"/api/v1/agencies/me/tours/{tour_id}", json={"priceFrom": 465000, "seatsLeft": 12}, headers=agency_headers)
    assert edit_tour_res.status_code == 200
    assert edit_tour_res.json()["priceFrom"] == 465000
    assert edit_tour_res.json()["seatsLeft"] == 12

    # 5. Получение бронирований агентства
    bookings_res = client.get("/api/v1/agencies/me/bookings", headers=agency_headers)
    assert bookings_res.status_code == 200
    bookings = bookings_res.json()
    if len(bookings) > 0:
        target_booking = bookings[0]
        # 6. Смена статуса бронирования
        patch_res = client.patch(
            f"/api/v1/agencies/me/bookings/{target_booking['id']}/status",
            json={"status": "confirmed", "note": "Бронь подтверждена отелем"},
            headers=agency_headers,
        )
        assert patch_res.status_code == 200
        assert patch_res.json()["status"] == "confirmed"

    # 7. Финансовый баланс агентства (10% комиссия)
    fin_res = client.get("/api/v1/agencies/me/finances", headers=agency_headers)
    assert fin_res.status_code == 200
    fin_data = fin_res.json()
    assert "totalSalesKzt" in fin_data
    assert "commissionRate" in fin_data
    assert fin_data["commissionRate"] == 0.10
    assert "totalCommissionEarned" in fin_data
    assert "availableBalanceKzt" in fin_data

    # 8. Заявка на вывод средств (если есть доступный баланс)
    avail = fin_data["availableBalanceKzt"]
    if avail > 1000:
        payout_amount = min(50000, avail)
        payout_res = client.post("/api/v1/agencies/me/payout-request", json={
            "amount": payout_amount,
            "iban": "KZ123456789012345678",
            "bankName": "Kaspi Bank",
            "comment": "Выплата комиссии за октябрь",
        }, headers=agency_headers)
        assert payout_res.status_code == 201
        payout_data = payout_res.json()
        assert payout_data["amount"] == payout_amount
        assert payout_data["status"] == "pending"

    # 9. Удаление созданного тура
    del_res = client.delete(f"/api/v1/agencies/me/tours/{tour_id}", headers=agency_headers)
    assert del_res.status_code == 204


def test_legal_compliance_and_tour_code_flow():
    """Тест юридического комплаенса: обязательный акцепт оферты и генерация Туркода."""
    # 1. Попытка бронирования без акцепта оферты (termsAccepted=False) -> HTTP 400
    reject_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Отказник Без Оферты",
        "customerPhone": "+7 701 000 00 00",
        "customerEmail": "no-terms@sapar.kz",
        "guestsCount": 1,
        "paymentMethod": "Kaspi Pay",
        "termsAccepted": False,
    })
    assert reject_res.status_code == 400
    assert "публичной оферты" in reject_res.json()["detail"].lower()

    # 2. Успешное бронирование с принятием оферты (termsAccepted=True) -> HTTP 201 + Туркод
    accept_res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n",
        "customerName": "Добросовестный Турист",
        "customerPhone": "+7 701 111 22 33",
        "customerEmail": "accepted-terms@sapar.kz",
        "guestsCount": 2,
        "paymentMethod": "Kaspi Pay",
        "termsAccepted": True,
    })
    assert accept_res.status_code == 201
    booking_data = accept_res.json()
    assert booking_data["termsAccepted"] is True
    assert "tourCode" in booking_data
    assert booking_data["tourCode"].startswith("TK-KZ-2026-")

    # 3. Генерация PDF-ваучера с Туркодом и юридической информацией
    voucher_res = client.get(f"/api/v1/bookings/{booking_data['id']}/voucher.pdf")
    assert voucher_res.status_code == 200
    assert voucher_res.headers["content-type"] == "application/pdf"
    assert len(voucher_res.content) > 1000


# ==================== xPayment (Kaspi Pay) webhook ====================
import hashlib as _hashlib
import hmac as _hmac
import json as _json
import uuid as _uuid

from app.core.config import settings as _settings
from app.payments.models import Payment as _Payment
from app.payments.models import XPaymentWebhookDelivery as _XPDelivery
from app.payments.providers.xpayment import XPaymentProvider as _XPProvider

_XP_WEBHOOK_URL = "/api/v1/payments/xpayment/webhook"
_XP_TEST_SECRET = "unit_test_webhook_secret"


def _xp_sign(raw: bytes, secret: str = _XP_TEST_SECRET) -> str:
    return _hmac.new(secret.encode(), raw, _hashlib.sha256).hexdigest()


def _xp_event(payment_id, delivery_id, event="payment.completed", merchant_order_id=None):
    body = {
        "event": event,
        "event_version": "1",
        "delivery_id": delivery_id,
        "attempt_number": 1,
        "source": "xpayment",
        "payment_id": payment_id,
        "created_at": "2026-12-03T10:00:00Z",
        "environment": "sandbox",
    }
    if merchant_order_id:
        body["merchant_order_id"] = merchant_order_id
    return _json.dumps(body).encode("utf-8")


def test_xpayment_webhook_bad_signature_401(monkeypatch):
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", _XP_TEST_SECRET)
    raw = _xp_event("pay-bad", str(_uuid.uuid4()))
    res = client.post(
        _XP_WEBHOOK_URL,
        content=raw,
        headers={"X-xPayment-Signature": "0" * 64, "Content-Type": "application/json"},
    )
    assert res.status_code == 401


def test_xpayment_webhook_missing_secret_401(monkeypatch):
    # Без секрета обработчик обязан отклонять любое событие
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", None)
    raw = _xp_event("pay-x", str(_uuid.uuid4()))
    res = client.post(
        _XP_WEBHOOK_URL,
        content=raw,
        headers={"X-xPayment-Signature": _xp_sign(raw), "Content-Type": "application/json"},
    )
    assert res.status_code == 401


def test_xpayment_webhook_valid_unknown_payment_200(monkeypatch):
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", _XP_TEST_SECRET)
    monkeypatch.setattr(
        _XPProvider, "fetch_payment", lambda self, pid: {"status": "COMPLETED", "amount": 100}
    )
    raw = _xp_event("pay-unknown-" + _uuid.uuid4().hex, str(_uuid.uuid4()))
    res = client.post(
        _XP_WEBHOOK_URL,
        content=raw,
        headers={"X-xPayment-Signature": _xp_sign(raw), "Content-Type": "application/json"},
    )
    assert res.status_code == 200


def test_xpayment_webhook_compact_json_signature_200(monkeypatch):
    # xPayment шлёт компактный JSON (без пробелов). Подпись должна сойтись
    # по сырым байтам: middleware не вправе пересобирать тело вебхука.
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", _XP_TEST_SECRET)
    monkeypatch.setattr(
        _XPProvider, "fetch_payment", lambda self, pid: {"status": "COMPLETED", "amount": 100}
    )
    body = _json.loads(_xp_event("pay-compact-" + _uuid.uuid4().hex, str(_uuid.uuid4())))
    raw = _json.dumps(body, separators=(",", ":")).encode("utf-8")
    res = client.post(
        _XP_WEBHOOK_URL,
        content=raw,
        headers={"X-xPayment-Signature": _xp_sign(raw), "Content-Type": "application/json"},
    )
    assert res.status_code == 200


def test_raw_body_bypass_only_for_payment_webhooks():
    # Сырое тело сохраняется только для подписанных платёжных вебхуков;
    # остальные */webhook (например, CRM-телефония) по-прежнему санитизируются.
    from app.core.security_middleware import RAW_BODY_WEBHOOK_PATHS

    assert _XP_WEBHOOK_URL in RAW_BODY_WEBHOOK_PATHS
    assert "/api/v1/crm/calls/webhook" not in RAW_BODY_WEBHOOK_PATHS


def test_xpayment_webhook_updates_order(monkeypatch):
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", _XP_TEST_SECRET)
    monkeypatch.setattr(
        _XPProvider, "fetch_payment", lambda self, pid: {"status": "COMPLETED", "amount": 24500}
    )
    ext_id = "xp-" + _uuid.uuid4().hex
    db = TestingSessionLocal()
    try:
        db.add(
            _Payment(
                id="PAY-" + _uuid.uuid4().hex[:8].upper(),
                booking_id="booking-does-not-exist",
                amount=24500,
                currency="KZT",
                provider="xpayment",
                payment_method="Kaspi Pay",
                status="pending",
                external_transaction_id=ext_id,
            )
        )
        db.commit()
    finally:
        db.close()
    raw = _xp_event(ext_id, str(_uuid.uuid4()))
    res = client.post(
        _XP_WEBHOOK_URL,
        content=raw,
        headers={"X-xPayment-Signature": _xp_sign(raw), "Content-Type": "application/json"},
    )
    assert res.status_code == 200
    db = TestingSessionLocal()
    try:
        pay = db.query(_Payment).filter(_Payment.external_transaction_id == ext_id).first()
        assert pay is not None and pay.status == "success"
    finally:
        db.close()


def test_xpayment_webhook_duplicate_delivery_processed_once(monkeypatch):
    monkeypatch.setattr(_settings, "xpayment_webhook_secret", _XP_TEST_SECRET)
    calls = {"n": 0}

    def _fake_fetch(self, pid):
        calls["n"] += 1
        return {"status": "COMPLETED", "amount": 100}

    monkeypatch.setattr(_XPProvider, "fetch_payment", _fake_fetch)
    delivery_id = str(_uuid.uuid4())
    raw = _xp_event("pay-dup-" + _uuid.uuid4().hex, delivery_id)
    headers = {"X-xPayment-Signature": _xp_sign(raw), "Content-Type": "application/json"}
    r1 = client.post(_XP_WEBHOOK_URL, content=raw, headers=headers)
    r2 = client.post(_XP_WEBHOOK_URL, content=raw, headers=headers)
    assert r1.status_code == 200 and r2.status_code == 200
    # Повтор доставки не перечитывает платёж
    assert calls["n"] == 1
    db = TestingSessionLocal()
    try:
        cnt = (
            db.query(_XPDelivery)
            .filter(_XPDelivery.delivery_id == delivery_id)
            .count()
        )
        assert cnt == 1
    finally:
        db.close()












# ==================== БОЕВОЙ РЕЖИМ: КОДЫ НЕ УТЕКАЮТ ====================

@pytest.fixture
def production_settings(monkeypatch):
    """Настройки как на сервере: ENVIRONMENT=production, DEBUG=false, SMS/SMTP не заданы."""
    from app.core.config import settings
    monkeypatch.setattr(settings, "environment", "production")
    monkeypatch.setattr(settings, "debug", False)
    monkeypatch.setattr(settings, "sms_provider", "mock")
    monkeypatch.setattr(settings, "sms_api_key", None)
    monkeypatch.setattr(settings, "smtp_host", None)
    return settings


def test_production_sms_otp_is_not_returned_and_not_faked(production_settings):
    from app.core.cache import cache
    phone = "+77015550101"
    cache.delete(f"sapar:sms_cooldown:{phone}")
    cache.delete(f"sapar:otp:{phone}")

    res = client.post("/api/v1/auth/sms/send-otp", json={"phone": phone})
    # Шлюз не настроен: не делаем вид, что SMS ушло, и тем более не отдаём код в ответе
    assert res.status_code == 400
    assert "devCode" not in res.text
    assert cache.get(f"sapar:otp:{phone}") is None


def test_production_sms_otp_hides_code_when_gateway_works(production_settings, monkeypatch):
    from app.auth import sms_service
    from app.core.cache import cache
    phone = "+77015550102"
    cache.delete(f"sapar:sms_cooldown:{phone}")
    monkeypatch.setattr(production_settings, "sms_provider", "mobizon")
    monkeypatch.setattr(production_settings, "sms_api_key", "test-key")

    async def fake_send(_phone, _text):
        return True, "ok"

    monkeypatch.setattr(sms_service, "send_sms_via_provider", fake_send)
    res = client.post("/api/v1/auth/sms/send-otp", json={"phone": phone})
    assert res.status_code == 200
    assert res.json()["devCode"] is None


def test_production_email_codes_need_smtp(production_settings):
    res = client.post("/api/v1/auth/email/send-code", json={"email": "admin@sapar.kz"})
    assert res.status_code == 503

    # Одинаковый ответ для существующего и несуществующего аккаунта
    for ident in ("admin@sapar.kz", "nobody-here@sapar.kz"):
        res = client.post("/api/v1/auth/forgot-password", json={"identifier": ident})
        assert res.status_code == 503


def test_production_email_code_is_sent_not_returned(production_settings, monkeypatch):
    from app.notifications.providers import NotificationResult, email_provider

    monkeypatch.setattr(production_settings, "smtp_host", "smtp.example.com")
    monkeypatch.setattr(production_settings, "smtp_user", "robot@example.com")
    monkeypatch.setattr(production_settings, "smtp_password", "secret")
    sent = []

    def fake_send(**kwargs):
        sent.append(kwargs)
        return NotificationResult(success=True, channel="email", detail="sent")

    monkeypatch.setattr(email_provider, "send", fake_send)
    res = client.post("/api/v1/auth/forgot-password", json={"identifier": "admin@sapar.kz"})
    assert res.status_code == 200
    assert res.json()["devCode"] is None
    assert len(sent) == 1 and sent[0]["to"] == "admin@sapar.kz"


# ==================== Предстартовые исправления ====================

def _pay_and_complete(fake_xpayment, booking_id, phone="+77010000000"):
    pay = client.post("/api/v1/payments/initiate", json={
        "bookingId": booking_id, "paymentMethod": "Kaspi Pay", "customerPhone": phone,
    })
    assert pay.status_code == 201, pay.text
    pay = pay.json()
    ext_id = next(pid for pid, p in fake_xpayment.payments.items() if p["merchant_order_id"] == pay["paymentId"])
    return pay, ext_id


def test_promo_code_reduces_amount_sent_to_kaspi(fake_xpayment):
    tour = client.get("/api/v1/tours/antalya-7n").json()
    res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Промо Тест", "customerPhone": "+77010000011",
        "customerEmail": "promo@test.kz", "guestsCount": 1, "promoCode": " sapar10 ",
    })
    assert res.status_code == 201, res.text
    b = res.json()
    discount = int(tour["priceFrom"] * 0.10 + 0.5)
    assert b["promoCode"] == "SAPAR10"
    assert b["discountAmount"] == discount
    assert b["totalPrice"] == tour["priceFrom"] + 9800 - discount
    pay, ext_id = _pay_and_complete(fake_xpayment, b["id"])
    assert pay["amount"] == b["totalPrice"]
    assert fake_xpayment.payments[ext_id]["amount"] == b["totalPrice"]


def test_invalid_promo_code_rejected():
    res = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Промо Тест", "customerPhone": "+77010000012",
        "customerEmail": "promo2@test.kz", "guestsCount": 1, "promoCode": "NO_SUCH_CODE",
    })
    assert res.status_code == 400


def test_referral_reward_revoked_after_refund(fake_xpayment):
    reg = client.post("/api/v1/auth/register", json={
        "email": "refund_blogger@sapar.kz", "password": "BloggerPassword2026!",
        "fullName": "Блогер Возврат", "phone": "+77081110099", "role": "client",
    })
    headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}
    code = client.get("/api/v1/referrals/me", headers=headers).json()[0]["code"]
    b = client.post("/api/v1/bookings", json={
        "tourId": "dubai-5n", "customerName": "Клиент", "customerPhone": "+77010000013",
        "customerEmail": "c@test.kz", "guestsCount": 1, "referralCode": code,
    }).json()
    pay, ext_id = _pay_and_complete(fake_xpayment, b["id"])
    fake_xpayment.payments[ext_id]["status"] = "COMPLETED"
    client.post(f"/api/v1/payments/{pay['paymentId']}/confirm")
    assert client.get("/api/v1/referrals/stats", headers=headers).json()["balance"] == b["referralReward"]

    r = client.post(f"/api/v1/payments/{pay['paymentId']}/refund", json={}, headers=_admin_headers())
    assert r.status_code == 200, r.text
    stats = client.get("/api/v1/referrals/stats", headers=headers).json()
    assert stats["balance"] == 0
    assert stats["totalBookings"] == 0


def test_retire_demo_data_hides_demo_agencies_and_logins():
    from app.agencies.models import Agency
    from app.auth.models import User
    from app.seed import retire_demo_data
    from app.tours.models import Tour

    db = TestingSessionLocal()
    try:
        db.add(Tour(**{
            c.name: getattr(db.get(Tour, "antalya-7n"), c.name)
            for c in Tour.__table__.columns if c.name not in ("id", "title")
        }, id="test-payment-100", title="ТЕСТ оплаты 100 ₸"))
        db.commit()
        retire_demo_data(db)
        retire_demo_data(db)  # повторный запуск ничего не ломает
        assert db.query(Agency).filter(Agency.is_hidden.is_(False)).count() == 0
        assert db.query(Tour).filter(Tour.is_active.is_(True)).count() == 0
        assert db.query(User).filter(User.email == "turan@sapar.kz").first().is_active is False
    finally:
        # возвращаем демо-данные для остальных тестов
        db.query(Agency).update({Agency.is_hidden: False})
        db.query(Tour).update({Tour.is_active: True})
        db.query(Tour).filter(Tour.id == "test-payment-100").delete()
        for u in db.query(User).filter(User.email.in_(["turan@sapar.kz", "voyage@sapar.kz", "aigerim@mail.kz"])):
            from app.core.security import get_password_hash
            u.is_active = True
            u.hashed_password = get_password_hash("User123!" if u.email == "aigerim@mail.kz" else "Agency123!")
        from app.referrals.models import ReferralPartner
        db.query(ReferralPartner).filter(ReferralPartner.code.in_(["TRAVEL_KZ", "SAPAR_SPECIAL"])).update(
            {ReferralPartner.is_active: True}, synchronize_session=False)
        db.commit()
        db.close()
        from app.core.cache import cache
        cache.delete_pattern("sapar:cache:tours:*")

    res = client.post("/api/v1/auth/login", json={"email": "turan@sapar.kz", "password": "Agency123!"})
    assert res.status_code == 200  # данные восстановлены


def test_inactive_tour_cannot_be_booked():
    from app.tours.models import Tour
    db = TestingSessionLocal()
    db.query(Tour).filter(Tour.id == "italy-visa-7n").update({Tour.is_active: False})
    db.commit()
    try:
        res = client.post("/api/v1/bookings", json={
            "tourId": "italy-visa-7n", "customerName": "Х", "customerPhone": "+77010000014",
            "customerEmail": "x@test.kz", "guestsCount": 1,
        })
        assert res.status_code == 404
    finally:
        db.query(Tour).filter(Tour.id == "italy-visa-7n").update({Tour.is_active: True})
        db.commit()
        db.close()


def test_public_privacy_and_delete_account_pages():
    for path, marker in (
        ("/api/v1/legal/privacy", "071104550476"),
        ("/api/v1/legal/delete-account", "/auth/me"),
    ):
        res = client.get(path)
        assert res.status_code == 200
        assert res.headers["content-type"].startswith("text/html")
        assert marker in res.text
        assert "ИП ЖОЛДЫБАЙ" in res.text


def test_delete_account_keeps_paid_bookings():
    reg = client.post("/api/v1/auth/register", json={
        "email": "to_delete@test.kz", "password": "DeleteMe2026!", "fullName": "Удаляемый",
        "phone": "+77010000015", "role": "client",
    })
    headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}
    b = client.post("/api/v1/bookings", headers=headers, json={
        "tourId": "dubai-5n", "customerName": "Удаляемый", "customerPhone": "+77010000015",
        "customerEmail": "to_delete@test.kz", "guestsCount": 1,
    }).json()
    assert client.delete("/api/v1/auth/me", headers=headers).status_code == 204
    from app.bookings.models import Booking
    db = TestingSessionLocal()
    try:
        kept = db.get(Booking, b["id"])
        assert kept is not None and kept.user_id is None
    finally:
        db.close()


def test_guest_cannot_buy_tour_or_ticket():
    guest = TestClient(app)
    res = guest.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Гость", "customerPhone": "+77010000020",
        "customerEmail": "guest@test.kz", "guestsCount": 1,
    })
    assert res.status_code == 401
    assert "Войдите" in res.json()["detail"]
    flight_id = "FLT-KC853"
    res = guest.post("/api/v1/tickets/book", json={
        "flight_id": flight_id, "customer_name": "Гость", "customer_phone": "+77010000020", "document_number": "990101300000",
        "customer_email": "guest@test.kz", "passengers_count": 1,
    })
    assert res.status_code == 401


def test_cannot_pay_someone_elses_booking(fake_xpayment):
    b = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Чужая", "customerPhone": "+77010000021",
        "customerEmail": "own@test.kz", "guestsCount": 1,
    }).json()
    other = client.post("/api/v1/auth/register", json={
        "email": "other_buyer@test.kz", "password": "OtherPass2026!", "fullName": "Другой",
        "phone": "+77019990001", "role": "client",
    }).json()["access_token"]
    res = client.post("/api/v1/payments/initiate", headers={"Authorization": f"Bearer {other}"}, json={
        "bookingId": b["id"], "paymentMethod": "Kaspi Pay", "customerPhone": "+77010000021",
    })
    assert res.status_code == 403


def test_guest_order_cannot_be_paid(fake_xpayment):
    from app.bookings.models import Booking
    b = client.post("/api/v1/bookings", json={
        "tourId": "antalya-7n", "customerName": "Старая гостевая", "customerPhone": "+77010000022",
        "customerEmail": "old_guest@test.kz", "guestsCount": 1,
    }).json()
    db = TestingSessionLocal()
    db.query(Booking).filter(Booking.id == b["id"]).update({Booking.user_id: None})
    db.commit()
    db.close()
    res = TestClient(app).post("/api/v1/payments/initiate", json={
        "bookingId": b["id"], "paymentMethod": "Kaspi Pay", "customerPhone": "+77010000022",
    })
    assert res.status_code == 401


def test_register_payload_from_app_snake_case():
    """Приложение шлёт full_name/agency_name в snake_case — регистрация должна проходить."""
    res = client.post("/api/v1/auth/register", json={
        "email": "app_payload_user@gmail.com", "password": "Qwerty12345",
        "full_name": "Айгерим Сериковна", "phone": "+7 701 234 56 78",
        "role": "client", "agency_name": None,
    })
    assert res.status_code == 201, res.text
    assert res.json()["full_name"] == "Айгерим Сериковна"


def test_register_invalid_email_returns_readable_422():
    """Опечатка в email: 422 с понятным текстом на русском в detail."""
    res = client.post("/api/v1/auth/register", json={
        "email": "user@gmail", "password": "Qwerty12345", "full_name": "Тест",
    })
    assert res.status_code == 422
    body = res.json()
    assert isinstance(body["detail"], str)
    assert "email" in body["detail"]
    assert body["errors"][0]["loc"] == ["body", "email"]

    res = client.post("/api/v1/auth/register", json={
        "email": "87011234567", "password": "Qwerty12345", "full_name": "Тест",
    })
    assert res.status_code == 422
    assert "номер телефона" in res.json()["detail"]


def test_register_cannot_self_assign_admin_role():
    """Через открытую регистрацию нельзя получить роль admin."""
    res = client.post("/api/v1/auth/register", json={
        "email": "wannabe_admin@gmail.com", "password": "Qwerty12345",
        "full_name": "Не Админ", "role": "admin",
    })
    assert res.status_code == 201, res.text
    assert res.json()["role"] == "client"
