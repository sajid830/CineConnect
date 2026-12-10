from contextlib import asynccontextmanager
from typing import Optional
from fastapi import FastAPI, Request, WebSocket, Query, status
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import HTMLResponse, JSONResponse
from fastapi.openapi.utils import get_openapi
from starlette.exceptions import HTTPException as StarletteHTTPException

from app.api.v1.api import api_router
from app.api.websocket import chat_websocket_endpoint
from app.core.config import settings
from app.core.logging import logger
from app.db.init_db import init_db
from app.schemas.health import HealthResponse


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application lifecycle management."""
    logger.info(f"Starting {settings.APP_NAME} in '{settings.APP_ENV}' environment...")
    logger.info(f"Configured CORS origins: {settings.CORS_ORIGINS}")

    # Production JWT configuration validation
    settings.validate_production_jwt_config()

    # Database connectivity verification
    db_connected = await init_db()
    if not db_connected:
        logger.warning(
            "PostgreSQL database was not reachable at startup. "
            "Database connectivity will be re-attempted on request."
        )

    # Storage buckets initialization (non-blocking if MinIO is not running)
    try:
        from app.services.storage import init_storage_buckets
        init_storage_buckets()
    except Exception as e:
        logger.warning(f"MinIO bucket initialization deferred: {e}")

    yield

    # Clean up asynchronous HTTP client on shutdown
    try:
        from app.core.security import jwk_manager
        await jwk_manager.aclose()
    except Exception as e:
        logger.warning(f"Error closing JWK manager client: {e}")

    logger.info(f"Shutting down {settings.APP_NAME}...")


app = FastAPI(
    title=settings.APP_NAME,
    description="CineConnect Backend API – Enterprise asynchronous platform supporting Talent and Production House interfaces.",
    version="1.0.0",
    docs_url="/docs",
    redoc_url="/redoc",
    openapi_url="/openapi.json",
    lifespan=lifespan,
    swagger_ui_parameters={"persistAuthorization": True},
)

# Custom OpenAPI schema to register BearerAuth for Swagger UI
def custom_openapi():
    if app.openapi_schema:
        return app.openapi_schema
    openapi_schema = get_openapi(
        title=app.title,
        version=app.version,
        description=app.description,
        routes=app.routes,
    )
    openapi_schema["components"]["securitySchemes"] = {
        "BearerAuth": {
            "type": "http",
            "scheme": "bearer",
            "bearerFormat": "JWT",
            "description": "Enter Supabase JWT token (Bearer token).",
        }
    }
    # Apply security globally or per endpoint
    openapi_schema["security"] = [{"BearerAuth": []}]
    app.openapi_schema = openapi_schema
    return app.openapi_schema

app.openapi = custom_openapi

# CORS Middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"],
    allow_headers=["*"],
)


# Exception Handlers
@app.exception_handler(StarletteHTTPException)
async def http_exception_handler(request: Request, exc: StarletteHTTPException):
    return JSONResponse(
        status_code=exc.status_code,
        content={
            "status": "error",
            "code": exc.status_code,
            "detail": exc.detail,
        },
    )


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(request: Request, exc: RequestValidationError):
    return JSONResponse(
        status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
        content={
            "status": "error",
            "code": status.HTTP_422_UNPROCESSABLE_ENTITY,
            "detail": "Request validation failed",
            "errors": exc.errors(),
        },
    )


@app.exception_handler(Exception)
async def generic_exception_handler(request: Request, exc: Exception):
    logger.error(f"Unhandled exception on {request.method} {request.url}: {exc}", exc_info=True)
    return JSONResponse(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        content={
            "status": "error",
            "code": status.HTTP_500_INTERNAL_SERVER_ERROR,
            "detail": "An internal server error occurred.",
        },
    )


# Root Health Check (GET /health)
@app.get(
    "/health",
    response_model=HealthResponse,
    tags=["Root"],
    summary="Root Service Health Status",
)
async def root_health() -> HealthResponse:
    """Root health check returning service operational status."""
    return HealthResponse(
        status="healthy",
        service="cineconnect-backend",
    )


# Email Confirmation / Auth Callback Landing Page (PC & Mobile Friendly)
@app.get("/auth-callback", response_class=HTMLResponse, include_in_schema=False)
async def auth_callback_page():
    """Renders a confirmation page when users click Supabase email verification links from PC or mobile."""
    html = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>CineConnect — Email Confirmed</title>
  <style>
    body {
      margin: 0;
      min-height: 100vh;
      display: flex;
      align-items: center;
      justify-content: center;
      background: #0b0c10;
      color: #f5f5f7;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      padding: 20px;
    }
    .card {
      max-width: 440px;
      width: 100%;
      background: #14161f;
      border: 1px solid #d4af37;
      border-radius: 16px;
      padding: 32px 24px;
      text-align: center;
      box-shadow: 0 12px 36px rgba(0, 0, 0, 0.5);
    }
    .icon {
      width: 64px;
      height: 64px;
      margin: 0 auto 18px;
      border-radius: 50%;
      background: rgba(212, 175, 55, 0.15);
      border: 2px solid #d4af37;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 30px;
      color: #d4af37;
    }
    h1 {
      margin: 0 0 10px;
      font-size: 22px;
      color: #d4af37;
    }
    p {
      margin: 0 0 22px;
      font-size: 15px;
      line-height: 1.5;
      color: #c7cad6;
    }
    .btn {
      display: inline-block;
      background: #d4af37;
      color: #0b0c10;
      font-weight: 700;
      text-decoration: none;
      padding: 12px 24px;
      border-radius: 10px;
      font-size: 14px;
    }
    .note {
      margin-top: 16px;
      font-size: 12px;
      color: #8b90a0;
    }
  </style>
</head>
<body>
  <div class="card">
    <div class="icon" id="status-icon">&#10003;</div>
    <h1 id="status-title">Email Confirmed Successfully!</h1>
    <p id="status-msg">
      Your CineConnect account is verified. Please return to the CineConnect app and go to the <strong>Sign In</strong> page.
    </p>
    <a class="btn" id="open-app-btn" href="cineconnect://auth-callback">Open CineConnect App</a>
    <div class="note">If you opened this email on another phone or computer, simply return to the device with CineConnect installed and go to the Sign In page.</div>
  </div>
  <script>
    (function () {
      var hash = window.location.hash || "";
      var search = window.location.search || "";
      var params = new URLSearchParams(search || hash.replace(/^#/, "?"));
      var err = params.get("error_description") || params.get("error");
      if (err) {
        document.getElementById("status-icon").textContent = "!";
        document.getElementById("status-title").textContent = "Verification Link Issue";
        document.getElementById("status-msg").textContent = decodeURIComponent(err.replace(/\\+/g, " "));
      }
      var target = "cineconnect://auth-callback" + search + hash;
      document.getElementById("open-app-btn").setAttribute("href", target);
    })();
  </script>
</body>
</html>"""
    return HTMLResponse(content=html, status_code=200)


# Real-Time Chat WebSocket Endpoint
@app.websocket("/ws/chat")
async def websocket_chat_route(websocket: WebSocket, token: Optional[str] = Query(None)):
    """WebSocket endpoint for real-time direct chat."""
    await chat_websocket_endpoint(websocket, token)


# Include API v1 Router
app.include_router(api_router, prefix=settings.API_V1_PREFIX)
