# Dvizh

[Выпуск сервера через GHCR и GitHub Actions](server/deploy/README.md)

[Документация проекта и сервисов](docs/README.md).

Серверный стек и Compose находятся в `server/src`. Инструкции для Flutter находятся в [app/src](app/src/README.md).

Для первого локального запуска перейдите в каталог сервера и создайте файл настроек, если его ещё нет.

```shell
cd server/src
cp -n .env.example .env_local
docker compose --env-file .env_local up --build
```

В PowerShell для первого копирования используйте `if (!(Test-Path .env_local)) { Copy-Item .env.example .env_local }`.
Для перехода со старого локального `.env` перенесите свои настройки в `.env_local` по новому шаблону.
Сохраните `COMPOSE_PROFILES=local-db,local-s3`. SeaweedFS использует отдельный том.
Если нужны старые файлы, сначала [перенесите объекты](server/deploy/README.md#storage).
Указывайте `--env-file .env_local` и для остальных команд, например `docker compose --env-file .env_local down`.

Сайт: **http://localhost:8080**. 

Для карты места события и подсказок адреса заполните ключи Яндекса в `server/src/.env_local`:
[подключение Яндекс Карт](server/src/web-app/docs/yandex-maps.md). Дальше используется та же команда запуска.

API изображений, черновиков и уведомлений: [MEDIA_LIFECYCLE_API.md](server/src/backend/docs/MEDIA_LIFECYCLE_API.md).

Основной пользовательский API: [профиль, личные списки и приглашения](server/src/backend/docs/PERSONAL_API.md).

[Вход и сессии для веба и Flutter](server/src/auth-api/docs/sessions.md).

[Подключение Flutter и каталог мобильного API](server/src/backend/docs/FLUTTER_API.md).

[Подпись, публикация и обновления Android](server/src/app-updates/README.md).

Контракт динамических настроек администратора: [вкладки, карточки и действия v2](server/src/backend/docs/SETTINGS_CONTRACT.md).

Создание событий: [единое место и автоматический часовой пояс](server/src/backend/docs/EVENT_PLACE_CONTRACT.md).

![img_2.png](docs/img_2.png)

## Сервисы

- `web-app` — единый HTTP-вход, раздаёт React, направляет `/api/auth/*` в `auth-api`, остальные `/api` в `backend` и `/updates/` в сервисы обновлений;
- `backend` — основной FastAPI API;
- `auth-api` — внутренний FastAPI-сервис аутентификации;
- [recommendation-service](server/src/recommendation-service/docs/README.md) — отдельный gRPC-сервис рекомендаций;
- `postgres` — основная реляционная база;
- `pgvector` — отдельный PostgreSQL с расширением pgvector;
- `database-init` — подготовка баз, ролей, прав, PostGIS и pgvector;
- `s3-init` — создание бакетов, пользователей IAM, политик и ключей доступа для сервисов;
- `seaweed` — локальное S3-хранилище SeaweedFS с отдельными бакетами медиа, обновлений и MLflow.

## Структура

Имя каждого каталога совпадает с именем сервиса в `compose.yaml`, а его
`Dockerfile` находится в корне каталога:

```text
auth-api/
backend/
database-init/
seaweed/
app-updates/
pgvector/
postgres/
recommendation-service/
web-app/
```

Python-сервисы `auth-api`, `backend` и `recommendation-service` имеют
одинаковый production-oriented layout:

```text
service/
├── src/
│   └── package/
│       ├── __init__.py
│       ├── config.py
│       └── main.py
├── tests/
├── .dockerignore
├── Dockerfile
├── pyproject.toml
└── uv.lock
```

Зависимости фиксируются отдельным `uv.lock` для каждого сервиса. Docker-образы
собираются в два этапа, устанавливают пакет в non-editable режиме и запускаются
от непривилегированного пользователя без uv и исходников в runtime-слое.

FastAPI-сервисы `backend` и `auth-api` используют единый API-слой внутри Python-пакета:

```text
src/<package>/
├── api/
│   ├── routers/   # HTTP-маршруты, включая system/health
│   ├── schemas/   # схемы запросов и ответов
│   └── errors.py  # обработчики ошибок HTTP
└── main.py        # приложение, lifespan и подключение роутеров
```

Правила предметной области остаются в сервисах, работа с БД — в слое хранения.
`recommendation-service` использует gRPC и сохраняет свою структуру.

Фронтенд `web-app` — React + TypeScript + Vite + Tailwind CSS:

```text
web-app/
├── src/
│   ├── api/          # запросы к backend (/api/...)
│   ├── app/          # роутинг и текущий пользователь
│   ├── components/
│   │   ├── ui/       # базовые компоненты: Button, Input, Tag, Toggle…
│   │   ├── widgets/  # шапка, карточка события, лента, фильтры, календарь
│   │   ├── layouts/
│   │   └── pages/    # афиша, событие, создание события, календарь, профиль, вход
│   ├── hooks/
│   ├── models/       # типы, повторяющие DTO backend
│   ├── styles/       # дизайн-токены и глобальные стили
│   └── utils/
├── public/
├── nginx.conf        # раздача сборки и прокси /api в backend
├── Dockerfile
├── package.json
└── vite.config.ts
```

Docker-образ `web-app` собирается в два этапа: на Node собирается фронтенд,
а в runtime-слое остаётся только непривилегированный nginx со статикой.

## HTTP-вход

Compose публикует порт 8002 контейнера web-app на `APP_BIND_HOST:APP_PORT`
(по умолчанию `0.0.0.0:8080`). Чтобы открыть сайт в локальной сети,
используйте адрес хоста и опубликованный порт. Локальные настройки задаются в `server/src/.env_local`.

Для публичного доступа направьте HTTPS с внешнего прокси на этот HTTP-вход.
Сохраняйте Host, передавайте X-Forwarded-Proto и разрешите тело до 513 МиБ
для POST /updates/v1/publish. Остальные загрузки ограничены MEDIA_MAX_MIB.
Сертификаты и маршрутизация доменов управляются инфраструктурой.

## Запуск

Как запустить проект в Docker, открыть Swagger и работать с сервисами локально,
описано в [RUNNING.md](RUNNING.md).

## README отдельных компонентов

- [Сервис рекомендаций](server/src/recommendation-service/docs/README.md) — устройство сервиса, gRPC-контракт, запуск и тестирование.
- [pgvector](server/src/pgvector/docs/README.md) — назначение векторной БД, схема хранения и настройка.
- [Alembic сервиса аутентификации](server/src/auth-api/alembic/README) — краткая справка об окружении миграций.
- [Роли аккаунтов](server/src/auth-api/docs/roles.md) — роли `user`/`admin` и начальный аккаунт администратора.

