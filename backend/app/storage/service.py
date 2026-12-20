"""Сервис загрузки медиа: валидация файла и сохранение через активный провайдер."""
import logging
import os
import uuid
from typing import Optional

from app.core.config import settings
from app.storage.providers import UploadResult, get_storage_provider

logger = logging.getLogger(__name__)

# Разрешённые типы изображений: MIME -> расширение
ALLOWED_IMAGE_TYPES = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/gif": ".gif",
}

# Билеты и документы к брони: PDF или фото/скан
ALLOWED_DOCUMENT_TYPES = {
    "application/pdf": ".pdf",
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
}

# Разрешённые папки для раскладки файлов
ALLOWED_FOLDERS = {"tours", "agencies", "misc", "documents"}


class UploadValidationError(Exception):
    """Ошибка валидации загружаемого файла (неверный тип или размер)."""


def _sniff_image_mime(data: bytes) -> Optional[str]:
    """Определяет реальный тип картинки по сигнатуре (magic bytes), а не по
    заголовку content-type из запроса — его клиент может подделать."""
    if len(data) < 12:
        return None
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return "image/gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    return None


def _resolve_extension(content_type: str, filename: str) -> str:
    """Расширение файла по MIME-типу, с запасным вариантом из имени."""
    ext = ALLOWED_IMAGE_TYPES.get(content_type)
    if ext:
        return ext
    _, dot_ext = os.path.splitext(filename or "")
    return dot_ext.lower() or ".bin"


def validate_image(*, content_type: str, size_bytes: int) -> None:
    """Проверяет тип и размер изображения. Бросает UploadValidationError."""
    if content_type not in ALLOWED_IMAGE_TYPES:
        allowed = ", ".join(sorted(ALLOWED_IMAGE_TYPES))
        raise UploadValidationError(
            f"Недопустимый тип файла '{content_type}'. Разрешены: {allowed}"
        )

    max_bytes = settings.max_upload_mb * 1024 * 1024
    if size_bytes > max_bytes:
        raise UploadValidationError(
            f"Файл слишком большой ({size_bytes // 1024} КБ). "
            f"Максимум — {settings.max_upload_mb} МБ"
        )
    if size_bytes == 0:
        raise UploadValidationError("Файл пустой")


def save_image(*, data: bytes, content_type: str, filename: str, folder: str = "misc") -> UploadResult:
    """Валидирует и сохраняет изображение, возвращает UploadResult."""
    validate_image(content_type=content_type, size_bytes=len(data))

    # Проверяем реальное содержимое, а не заявленный content-type: нельзя
    # загрузить HTML/скрипт/SVG под видом картинки (защита от хранимого XSS).
    real_mime = _sniff_image_mime(data)
    if real_mime is None or real_mime not in ALLOWED_IMAGE_TYPES:
        raise UploadValidationError(
            "Файл не является изображением JPG, PNG, WEBP или GIF"
        )
    # Расширение берём по реальному типу, а не по присланному content-type
    content_type = real_mime

    safe_folder = folder if folder in ALLOWED_FOLDERS else "misc"
    ext = _resolve_extension(content_type, filename)
    key = f"{safe_folder}/{uuid.uuid4().hex}{ext}"

    provider = get_storage_provider()
    result = provider.save(data=data, filename=key, content_type=content_type)
    logger.info("Загружен файл %s через backend=%s", result.key, result.backend)
    return result


def save_document(*, data: bytes, content_type: str, filename: str) -> UploadResult:
    """Сохраняет билет/документ к брони (PDF, JPG, PNG, WEBP).

    Имя файла — случайный UUID (128 бит), поэтому ссылку нельзя подобрать перебором.
    """
    content_type = (content_type or "").lower()
    if content_type not in ALLOWED_DOCUMENT_TYPES and (filename or "").lower().endswith(".pdf"):
        content_type = "application/pdf"  # некоторые браузеры присылают octet-stream
    if content_type not in ALLOWED_DOCUMENT_TYPES:
        raise UploadValidationError("Загрузите билет в формате PDF, JPG, PNG или WEBP")
    max_bytes = settings.max_upload_mb * 1024 * 1024
    if not data:
        raise UploadValidationError("Файл пустой")
    if len(data) > max_bytes:
        raise UploadValidationError(
            f"Файл слишком большой ({len(data) // 1024} КБ). Максимум — {settings.max_upload_mb} МБ"
        )
    if content_type == "application/pdf":
        if not data.startswith(b"%PDF"):
            raise UploadValidationError("Файл не похож на PDF")
    else:
        # Для картинок проверяем реальную сигнатуру, а не заявленный тип
        if _sniff_image_mime(data) != content_type:
            raise UploadValidationError("Файл не похож на изображение JPG, PNG или WEBP")

    key = f"documents/{uuid.uuid4().hex}{ALLOWED_DOCUMENT_TYPES[content_type]}"
    provider = get_storage_provider()
    result = provider.save(data=data, filename=key, content_type=content_type)
    logger.info("Загружен документ %s через backend=%s", result.key, result.backend)
    return result
