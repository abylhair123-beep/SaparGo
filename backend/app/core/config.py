from typing import List, Optional, Union
from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

# Небезопасный дефолт секрета. На бою он запрещён (см. _forbid_insecure_secret_in_prod):
# с известным ключом любой может подделать JWT и войти как админ.
INSECURE_DEFAULT_SECRET = "sapar-super-secret-key-change-in-production-2026"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "Sapar API"
    environment: str = "development"
    debug: bool = True
    api_v1_prefix: str = "/api/v1"

    secret_key: str = INSECURE_DEFAULT_SECRET
    access_token_expire_minutes: int = 60 * 24  # 1 day
    algorithm: str = "HS256"

    # PostgreSQL. Локально — опубликованный порт docker-контейнера (5433);
    # внутри docker-сети переопределяется на postgres:5432 (см. docker-compose.yml).
    database_url: str = "postgresql+psycopg2://sapar:sapar_secret@localhost:5433/sapar"
    cors_origins: Union[List[str], str] = ["*"]

    # --- xPayment (приём Kaspi Pay через xpayment.kz, API v2) ---
    # Тестовый ключ xapi_test_… работает в песочнице (без денег и Kaspi).
    # Боевой xapi_… — на бою. device_name: "test" в песочнице, имя боевой кассы на бою.
    # XPAYMENT_ENV — явный переключатель "sandbox" / "live". Он должен совпадать
    # с типом ключа: при несовпадении платежи не создаются (защита от ошибки в .env).
    xpayment_env: str = "sandbox"
    xpayment_api_key: Optional[str] = None
    xpayment_base_url: str = "https://api.xpayment.kz"
    xpayment_device_name: str = "test"
    xpayment_webhook_secret: Optional[str] = None

    # Другие провайдеры (Halyk Bank E-Pay / Карта)
    halyk_client_id: Optional[str] = None
    halyk_client_secret: Optional[str] = None
    halyk_terminal_id: Optional[str] = None
    halyk_api_url: str = "https://test-epay.halykbank.kz"
    halyk_test_mode: bool = True
    halyk_webhook_secret: Optional[str] = None

    # --- Уведомления о бронированиях ---
    # Telegram-бот для уведомлений турагентствам.
    # Получите токен у @BotFather и укажите TELEGRAM_BOT_TOKEN.
    # TELEGRAM_CHAT_ID — глобальный чат по умолчанию (если у агентства не задан свой).
    # Пока токен не указан, уведомления просто пишутся в лог (dev-режим).
    telegram_bot_token: Optional[str] = None
    telegram_chat_id: Optional[str] = None
    telegram_api_url: str = "https://api.telegram.org"

    # SMTP для писем клиентам. Если не настроен — письма пишутся в лог (dev-режим).
    smtp_host: Optional[str] = None
    smtp_port: int = 587
    smtp_user: Optional[str] = None
    smtp_password: Optional[str] = None
    smtp_from: Optional[str] = None  # Адрес отправителя; по умолчанию = smtp_user
    smtp_from_name: str = "Sapar"
    smtp_use_tls: bool = True

    # Публичное название сервиса для текстов уведомлений
    public_app_name: str = "Sapar"
    # Адрес сайта для ссылок, которые видят люди (реферальные ссылки блогеров и т.п.)
    site_url: str = "https://sapargo.kz"

    # --- Хранилище медиа (фото туров/отелей) ---
    # storage_backend: "local" (файлы на диске сервера) или "s3" (S3/MinIO).
    storage_backend: str = "local"
    upload_dir: str = "uploads"          # Папка для локальных файлов
    max_upload_mb: int = 5               # Максимальный размер файла, МБ
    public_base_url: Optional[str] = None  # Напр. http://localhost:8000; если None — берётся из запроса

    # S3 / MinIO (используется только при storage_backend="s3")
    s3_endpoint_url: Optional[str] = None  # MinIO: http://localhost:9000; AWS — оставить пустым
    s3_access_key: Optional[str] = None
    s3_secret_key: Optional[str] = None
    s3_bucket: str = "sapar-media"
    s3_region: str = "us-east-1"
    s3_public_url: Optional[str] = None    # Базовый URL для отдачи файлов (CDN/публичный MinIO)
    s3_use_ssl: bool = True

    # --- Redis & Кэширование популярных туров и категорий ---
    redis_url: str = "redis://localhost:6379/0"
    redis_enabled: bool = True
    cache_tours_ttl_seconds: int = 600       # 10 минут (5-15 мин по ТЗ)
    cache_categories_ttl_seconds: int = 900  # 15 минут

    # --- Защита от брутфорса и парсинга (Rate Limiting via slowapi) ---
    rate_limit_enabled: bool = True
    rate_limit_auth: str = "5/minute"        # Ограничение на логин и регистрацию
    rate_limit_tours: str = "60/minute"      # Ограничение на поиск и просмотр каталога
    rate_limit_storage_uri: Optional[str] = None  # По умолчанию memory:// или redis://

    # --- Мониторинг ошибок Sentry ---
    sentry_dsn: Optional[str] = None
    sentry_environment: str = "production"
    sentry_traces_sample_rate: float = 0.1

    # --- Резервное копирование БД в S3 ---
    backup_s3_bucket: Optional[str] = None
    backup_s3_endpoint_url: Optional[str] = None
    backup_s3_prefix: str = "sapar-db-backups"
    backup_retention_days: int = 7
    backup_local_dir: str = "backups"

    # --- Реферальная программа блогеров ---
    # Ставку комиссии задаёт только админ. Клиентское значение при создании
    # кампании обычным пользователем игнорируется, а на сервере жёстко
    # ограничено максимумом (защита от самоназначения 90% и увода денег).
    referral_commission_default: float = 3.0
    referral_commission_max: float = 10.0

    # --- SMS-шлюз и авторизация по телефону (Mobizon / KazInfoTech / Twilio) ---
    sms_provider: str = "mock"  # "mock", "mobizon", "kazinfotech", "twilio"
    sms_api_key: Optional[str] = None
    sms_api_url: Optional[str] = None
    sms_sender_name: str = "Sapar"
    sms_otp_expire_seconds: int = 300  # 5 минут срок действия OTP-кода

    @property
    def expose_dev_codes(self) -> bool:
        """Отдавать ли одноразовые коды (SMS/email) прямо в ответе API.

        Только для локальной разработки. На бою (ENVIRONMENT=production) — никогда,
        иначе любой может войти по чужому номеру или сбросить чужой пароль.
        """
        if self.environment.lower() == "production":
            return False
        return self.debug or self.environment.lower() == "development"

    @property
    def sms_is_configured(self) -> bool:
        provider = (self.sms_provider or "mock").lower()
        return provider != "mock" and bool(self.sms_api_key)

    @field_validator("cors_origins", mode="before")
    @classmethod
    def assemble_cors_origins(cls, v: Union[str, List[str]]) -> List[str]:
        if isinstance(v, str) and not v.startswith("["):
            return [i.strip() for i in v.split(",") if i.strip()]
        elif isinstance(v, list):
            return v
        return ["*"]

    @model_validator(mode="after")
    def _forbid_insecure_secret_in_prod(self) -> "Settings":
        """На бою отказываемся стартовать с дефолтным SECRET_KEY: иначе JWT
        подписан публично известным ключом и любой может войти как админ."""
        if self.environment.lower() == "production" and self.secret_key == INSECURE_DEFAULT_SECRET:
            raise ValueError(
                "SECRET_KEY не задан в production. Сгенерируйте его: "
                "python -c \"import secrets;print(secrets.token_urlsafe(48))\" "
                "и пропишите в backend/.env (SECRET_KEY=...)."
            )
        return self


settings = Settings()
