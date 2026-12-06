"""Публичные страницы для сторов: политика конфиденциальности и удаление аккаунта.

Google Play и App Store требуют, чтобы обе страницы открывались по веб-ссылке
без входа в приложение:
  https://sapargo.kz/api/v1/legal/privacy
  https://sapargo.kz/api/v1/legal/delete-account
"""
from functools import lru_cache
from pathlib import Path

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

router = APIRouter(prefix="/legal", tags=["Правовые страницы"])

_PAGES_DIR = Path(__file__).parent / "pages"


@lru_cache(maxsize=None)
def _page(name: str) -> str:
    return (_PAGES_DIR / name).read_text(encoding="utf-8")


@router.get("/privacy", response_class=HTMLResponse, include_in_schema=False)
def privacy_policy() -> HTMLResponse:
    return HTMLResponse(_page("privacy.html"), headers={"Cache-Control": "public, max-age=3600"})


@router.get("/delete-account", response_class=HTMLResponse, include_in_schema=False)
def delete_account_page() -> HTMLResponse:
    return HTMLResponse(_page("delete-account.html"), headers={"Cache-Control": "public, max-age=3600"})
