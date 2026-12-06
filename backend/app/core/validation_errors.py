"""Понятные сообщения для ошибок валидации запроса (HTTP 422).

По умолчанию FastAPI отдаёт в `detail` список технических ошибок на английском.
Приложение показывает пользователю `detail` как строку, поэтому при опечатке
в email человек видел лишь «Ошибка регистрации (422)». Здесь `detail` —
короткий текст на русском, а исходный список остаётся в поле `errors`.
"""
from fastapi import Request
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

_FIELD_NAMES = {
    "email": "email",
    "password": "пароль",
    "new_password": "новый пароль",
    "newPassword": "новый пароль",
    "full_name": "имя",
    "fullName": "имя",
    "phone": "номер телефона",
    "code": "код",
    "agency_name": "название турагентства",
    "agencyName": "название турагентства",
}


def _message_for(error: dict) -> str:
    loc = [str(x) for x in error.get("loc", []) if x not in ("body", "query", "path")]
    field = loc[-1] if loc else ""

    if field == "email" and error.get("type") == "value_error":
        value = str(error.get("input") or "")
        if value and "@" not in value and sum(ch.isdigit() for ch in value) >= 7:
            return "В поле email указан номер телефона. Введите адрес почты, например name@mail.kz"
        return "Проверьте email: похоже, в адресе ошибка. Пример: name@mail.kz"

    name = _FIELD_NAMES.get(field, field)
    if error.get("type") == "missing":
        return f"Заполните поле «{name}»" if name else "Не все обязательные поля заполнены"
    if name:
        return f"Проверьте поле «{name}»"
    return "Проверьте введённые данные"


async def validation_exception_handler(request: Request, exc: RequestValidationError) -> JSONResponse:
    errors = jsonable_encoder(exc.errors())
    detail = _message_for(errors[0]) if errors else "Проверьте введённые данные"
    return JSONResponse(
        status_code=422,
        content={"detail": detail, "errors": errors},
    )
