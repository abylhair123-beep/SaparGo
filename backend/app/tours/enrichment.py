"""Дополнение карточки отеля данными из контент-API отелей (enrichment).

Когда турагентство не заполнило структурированную информацию об отеле
(`hotel_details`), сервер может подтянуть её из внешнего контент-API: год
открытия, тип и линия пляжа, число бассейнов и аквапарков, развлечения и
спорт, рестораны и бары с фото, а также раздел «Для детей».

Провайдер здесь — подключаемый интерфейс. Конкретный провайдер (с ключом и
договором) выбирается отдельно; пока он не настроен, enrichment ничего не
подставляет и карточка показывает только то, что заполнило агентство.

Как подключить реального провайдера:
  1. Реализовать `HotelContentProvider.fetch(...)`, возвращающий dict в формате
     `hotel_details` (см. ключи ниже), с фото и описаниями.
  2. Включить его в `get_provider()` по переменным окружения
     (HOTEL_CONTENT_PROVIDER / HOTEL_CONTENT_API_KEY).

Формат hotel_details (все поля необязательны):
  {
    "openedYear": int, "renovatedYear": int,
    "beachType": str, "beachLine": int, "beachDescription": str, "beachPhotos": [url],
    "poolsCount": int, "aquaparksCount": int, "poolsDescription": str, "poolsPhotos": [url],
    "entertainment": [str], "sport": [str], "entertainmentDescription": str, "entertainmentPhotos": [url],
    "restaurants": [{"name": str, "type": str, "description": str, "photos": [url]}],
    "bars": [{...}],
    "kids": [str], "kidsDescription": str, "kidsPhotos": [url]
  }
"""
from __future__ import annotations

import logging
import os
from typing import Optional

logger = logging.getLogger(__name__)


class HotelContentProvider:
    """Интерфейс провайдера контента об отелях."""

    def fetch(self, *, hotel_name: str, destination: str, stars: int) -> Optional[dict]:
        """Вернуть hotel_details для отеля или None, если данных нет."""
        raise NotImplementedError


class NullProvider(HotelContentProvider):
    """Провайдер по умолчанию: ничего не подставляет (нет ключа/договора)."""

    def fetch(self, *, hotel_name: str, destination: str, stars: int) -> Optional[dict]:
        return None


_provider: Optional[HotelContentProvider] = None


def get_provider() -> HotelContentProvider:
    """Текущий провайдер. Выбирается по окружению; по умолчанию — Null.

    Чтобы подключить реального провайдера, добавьте ветку по
    HOTEL_CONTENT_PROVIDER и верните его реализацию.
    """
    global _provider
    if _provider is not None:
        return _provider

    name = (os.getenv("HOTEL_CONTENT_PROVIDER") or "").strip().lower()
    # if name == "acme":
    #     _provider = AcmeHotelProvider(api_key=os.getenv("HOTEL_CONTENT_API_KEY"))
    if name in ("", "none", "null"):
        _provider = NullProvider()
    else:
        logger.warning("[enrichment] неизвестный HOTEL_CONTENT_PROVIDER=%s — отключаю", name)
        _provider = NullProvider()
    return _provider


def enrich_hotel_details(
    *,
    existing: Optional[dict],
    hotel_name: Optional[str],
    destination: str,
    stars: int,
) -> dict:
    """Вернуть hotel_details: заполненное агентством — как есть; иначе —
    пробуем дополнить из провайдера. Никогда не падаем: при любой ошибке
    возвращаем то, что было.
    """
    existing = existing or {}
    if existing:
        return existing  # агентство уже заполнило — не перетираем
    if not hotel_name:
        return existing
    try:
        fetched = get_provider().fetch(
            hotel_name=hotel_name,
            destination=destination,
            stars=stars or 0,
        )
        return fetched or existing
    except Exception as e:  # noqa: BLE001 — enrichment не должен ломать выдачу тура
        logger.warning("[enrichment] провайдер не ответил по '%s': %s", hotel_name, e)
        return existing
