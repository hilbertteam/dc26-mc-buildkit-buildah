# Multi-stage Dockerfile для демонстрации
# Показывает преимущества BuildKit (параллельная сборка)
#
# --mount=type=cache: Buildah 1.28+ принимает синтаксис без ошибки,
# но кеш эфемерный — не сохраняется между запусками pipeline.
# BuildKit сохраняет кеш в buildkitd state → реальное ускорение.

# ============================================
# Stage 1: Build frontend (параллельно с backend)
# ============================================
FROM node:18-alpine AS frontend

WORKDIR /app/frontend

# Копируем package files отдельно для лучшего кеширования
COPY frontend/package*.json ./

# Cache mount для npm (только BuildKit)
# syntax=docker/dockerfile:1.4
RUN --mount=type=cache,target=/root/.npm \
    npm ci --omit=dev

COPY frontend/ .
RUN npm run build

# ============================================
# Stage 2: Build backend (параллельно с frontend)
# ============================================
FROM python:3.11-slim AS backend

WORKDIR /app/backend

# Копируем requirements отдельно для кеширования
COPY backend/requirements.txt .

# Cache mount для pip (только BuildKit)
RUN --mount=type=cache,target=/root/.cache/pip \
    pip install --no-cache-dir -r requirements.txt

COPY backend/ .

# ============================================
# Stage 3: Final image
# ============================================
FROM nginx:alpine

# Labels для OCI
LABEL org.opencontainers.image.source="https://github.com/example/app"
LABEL org.opencontainers.image.description="Demo application"

# Копируем собранный frontend
COPY --from=frontend /app/frontend/dist /usr/share/nginx/html

# Копируем backend (как пример)
COPY --from=backend /app/backend /app/backend

# Nginx config
COPY nginx.conf /etc/nginx/nginx.conf

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]
