from pydantic_settings import BaseSettings, SettingsConfigDict
from pydantic import model_validator
from typing import Optional


class Settings(BaseSettings):
    ENVIRONMENT: str = "development"
    LOG_LEVEL: str = "INFO"
    PROJECT_NAME: str = "MeraVyapar AI API"
    API_V1_STR: str = "/api/v1"

    # Database
    DATABASE_URL: Optional[str] = None

    # Supabase Auth
    SUPABASE_URL: Optional[str] = None
    SUPABASE_PUBLISHABLE_KEY: Optional[str] = None
    SUPABASE_JWT_SECRET: str = "dev-secret-change-in-production-min-32-chars!!"

    # Internal ingestion (explicit, secure-by-default)
    INTERNAL_INGEST_API_KEY: Optional[str] = None
    ALLOW_INSECURE_INTERNAL_INGEST: bool = False

    # Redis
    REDIS_URL: Optional[str] = "redis://localhost:6379/0"

    # Supabase Storage & Service Key (Backend Only)
    SUPABASE_STORAGE_BUCKET: str = "financial-evidence"
    SUPABASE_SERVICE_ROLE_KEY: Optional[str] = None

    # Cloudflare R2
    CLOUDFLARE_R2_ENDPOINT: Optional[str] = None
    CLOUDFLARE_R2_ACCESS_KEY_ID: Optional[str] = None
    CLOUDFLARE_R2_SECRET_ACCESS_KEY: Optional[str] = None

    # External Provider Configuration & Modes
    EXTERNAL_PROVIDER_MODE: str = "simulation"  # Options: simulation, production, disabled
    WHATSAPP_PROVIDER: str = "simulation"
    WHATSAPP_PROVIDER_KEY: Optional[str] = None
    SMS_PROVIDER: str = "simulation"
    SMS_PROVIDER_KEY: Optional[str] = None
    PAYMENT_PROVIDER: str = "simulation"
    RAZORPAY_KEY_ID: Optional[str] = None
    RAZORPAY_KEY_SECRET: Optional[str] = None
    RAZORPAY_WEBHOOK_SECRET: Optional[str] = None

    model_config = SettingsConfigDict(
        env_file=[".env", "../.env"],
        env_file_encoding="utf-8",
        extra="ignore"
    )

    @model_validator(mode="after")
    def validate_production_secrets(self) -> "Settings":
        if self.ENVIRONMENT.lower() == "production":
            if not self.SUPABASE_JWT_SECRET or self.SUPABASE_JWT_SECRET == "dev-secret-change-in-production-min-32-chars!!":
                raise ValueError("SUPABASE_JWT_SECRET must be explicitly configured in production environment.")
        return self



settings = Settings()
