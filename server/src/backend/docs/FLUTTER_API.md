# Подключение Flutter к Движжу

Flutter и веб используют один сервер и одни продуктовые маршруты. Публичный
адрес для релизной сборки — `https://dvizzh.space`. В текущем Flutter-проекте
`API_ORIGIN` содержит только origin, а `ApiClient` добавляет `/api` к пути.

| Окружение | `API_ORIGIN` | Конфигурация Flutter |
| --- | --- | --- |
| Android Emulator, Docker на компьютере | `http://10.0.2.2:8080` | `config/android-local.json` |
| Физическое устройство в локальной сети | `http://<LAN-IP-компьютера>:8080` | Локальная debug-конфигурация |
| Релиз | `https://dvizzh.space` | `config/live.json`, после выкладки сервера |

Flutter запускается с `--dart-define-from-file=config/android-local.json`
или `--dart-define-from-file=config/live.json`. Из Docker наружу запросы
принимает `nginx`. Прокси `web-app` направляет `/api/auth/*` в `auth-api`,
остальные `/api/*` в `backend`. Порты контейнеров в приложении не нужны.

## OpenAPI

| Контракт | JSON | Swagger |
| --- | --- | --- |
| Аккаунт, вход и сессии | `/api/auth/openapi.json` | `/api/auth/docs` |
| События, профили, карта, медиа | `/api/openapi.json` | `/api/docs` |

Схемы формируются из фактических маршрутов и DTO. В Swagger для защищённых
операций выберите `DvizhBearer` и вставьте значение `access_token`.
Параметры и поля ответов общие для текущего веба и Flutter.

## Сессия и регистрация

| Операция | Метод и путь | Тело / ответ |
| --- | --- | --- |
| Проверить никнейм | `GET /api/auth/username-availability?username=…` | `{username, available}` |
| Создать аккаунт | `POST /api/auth/register` | `{username, email?, password}` → `201 {id, username, email}` |
| Войти | `POST /api/auth/mobile/login` | `{login, password}` → `200 {access_token, refresh_token, expires_in}` |
| Обновить токены | `POST /api/auth/mobile/refresh` | `{refresh_token}` → новая пара |
| Выйти | `POST /api/auth/mobile/logout` | `{refresh_token}` → `204` |
| Прочитать или изменить аккаунт | `GET/PATCH /api/auth/me` | `PATCH {username?, email?}`, ответ `{id, username, email, role}` |
| Сменить пароль | `POST /api/auth/password` | `{current_password, new_password}` → `204` |
| Управлять устройствами | `GET /api/auth/sessions`, `DELETE /api/auth/sessions/{id}` | Список сессий или `204` |

Для запросов с сессией передавайте `Authorization: Bearer <access_token>`.
После регистрации выполните вход, получите `id` и `username` из `/auth/me`
и загрузите `GET /api/users/{id}`. Если профиль ещё не создан, отправьте
`POST /api/users` с подтверждёнными `id`, `username` и `display_name`.
После прерванной регистрации повторный вход позволяет продолжить заполнение
профиля. При изменении никнейма сначала обновите аккаунт и затем синхронизируйте
поле в профиле.

После запуска локального стека проверьте три запроса с тестовым аккаунтом.

```http
POST /api/auth/mobile/login
Content-Type: application/json

{"login":"test_user","password":"<пароль тестового аккаунта>"}
```

```http
GET /api/auth/me
Authorization: Bearer <access_token из ответа>
```

```http
POST /api/events/discovery
Authorization: Bearer <access_token из ответа>
Content-Type: application/json

{"filters":{},"include_map":false,"limit":20}
```

### Точки подключения в существующем Flutter-проекте

1. В `lib/core/network/api_providers.dart` замените cookie-ориентированную
   сессию для реального API на Bearer-сессию. Access можно держать в памяти.
   Refresh храните в защищённом хранилище отдельно для каждого origin.
2. В `lib/features/auth/data/api_auth_repository.dart` переключите login/logout
   на `/auth/mobile/login` и `/auth/mobile/logout`. Сохраните существующие
   запросы `/auth/me` и создания профиля.
3. В Dio заведите один общий запрос обновления для всех параллельных `401`.
   Сам refresh выполняйте без перехватчика повторов. Сначала сохраните
   полученный refresh, затем повторите исходный запрос один раз. Обрабатывайте
   `401` от refresh как окончание сессии. При сетевой ошибке храните локальную
   сессию и показывайте возможность повторить. При явном выходе дождитесь
   `204` перед очисткой токенов, чтобы сервер отозвал сессию.
4. Оставьте разрешение URL в `ApiClient.resolveMedia`. Запросы изображений
   должны идти через тот же Dio к тому же origin и получать Bearer для
   закрытых изображений. Бинарные ответы читайте как bytes. При выходе или
   смене аккаунта очистите персональные данные и кэш изображений клиента.
5. Для mock-режима нужен тот же контракт выдачи токенов. Текущий mock
   обрабатывает веб-cookie. При миграции клиента переведите mock на мобильные
   маршруты, чтобы тесты проверяли тот же транспорт, что и реальный API.

Подробности TTL и отзыва — в [документации сессий](../../auth-api/docs/sessions.md).

## Продуктовые маршруты

`{me}` — ID из `GET /api/auth/me`. Поля `actor_id`, `organizer_id`,
`user_id` и `viewer_id` остались для совместимости DTO. Когда поле обозначает
того, кто действует или смотрит закрытый ресурс, сервер сверяет его с
подтверждённой сессией. ID другого человека передаётся только в поле,
которое явно обозначает адресата, например `invitee_id` или `friend_id`.

### Поиск, лента и карта

| Операция | Метод и путь | Доступ |
| --- | --- | --- |
| Тематики | `GET /api/tags` | Гость |
| Лента и маркеры | `POST /api/events/discovery` | Гость, с Bearer персонализируется |
| Начальное положение карты | `POST /api/events/discovery/bootstrap` | Гость, с Bearer персонализируется |
| Карточка события | `GET /api/events/{event_id}` | По видимости события |
| Подсказки и координаты | `GET /api/maps/suggest`, `GET /api/maps/geocode` | Гость |
| Часовой пояс | `POST /api/maps/timezone` | Гость, профильный fallback с Bearer |

Минимальный запрос ленты — `{"filters":{},"include_map":false,"limit":20}`.
Лента показывает опубликованные события `PUBLIC`. Для гостя не передавайте
`filters.viewer_id` и `filters.friends_of`. Для
следующей страницы используйте `feed.next_cursor`, сохраняя исходные
фильтры и область карты. После смены фильтра, сессии или ошибки `409`
сбросьте cursor и `selection_token` и запросите первую страницу.

Для тайлов Flutter использует отдельный источник. Ручка `/api/maps/config`
относится к Яндекс Картам в браузере. Подсказки и геокодирование могут
возвращать `503` при недоступности провайдера. Сохраните возможность ввести
адрес вручную.

### События и участие

| Операция | Метод и путь | Что передать |
| --- | --- | --- |
| Создать событие или черновик | `POST /api/events`, `POST /api/events/drafts` | `CreateEventDTO`, `organizer_id: me` |
| Изменить или удалить событие | `PUT/DELETE /api/events/{event_id}?actor_id={me}` | `PUT` с `UpdateEventDTO` |
| Опубликовать или отменить | `POST /api/events/{event_id}/publish`, `POST /api/events/{event_id}/cancel` | `{actor_id: me}` |
| Участники | `GET /api/events/{event_id}/participants` | Права просмотра события, заявки видны только тем, кому доступны |
| Вступить или подать заявку | `POST /api/events/{event_id}/participants` | `{user_id: me}` |
| Ответить на заявку | `PATCH /api/events/{event_id}/participants/{applicant_id}` | `{actor_id: me, accept, reason?}`, права организатора/менеджера |
| Выйти или отозвать свою заявку | `DELETE /api/events/{event_id}/participants/{me}` | Bearer текущего участника |

Сохраняйте отдельно `EventDTO.id` и `occurrence_id`. В путях
`/events/{event_id}` нужен ID события. Даты передавайте в ISO 8601 со
смещением, поле `timezone` задавайте идентификатором IANA. Цены и
координаты в некоторых DTO возвращаются строкой, схема указывает точный тип.
Карточка `UNLISTED` доступна по ссылке. Для `FRIENDS`, `PRIVATE` и
черновиков действуют правила доступа события. Приглашение на событие
`FRIENDS` можно отправить только пользователю, у которого есть доступ
к такому событию.

### Профиль, личные данные и связи

| Операция | Метод и путь |
| --- | --- |
| Публичный профиль | `GET /api/users/{id}` |
| Создать или обновить свой профиль | `POST /api/users`, `PATCH /api/users/{me}` |
| Календарь | `GET /api/users/{me}/calendar` |
| Созданные, участия, заявки | `GET /api/users/{me}/events?kind=organized` с `organized`, `participating` или `requested` |
| Черновики | `GET /api/users/{me}/drafts` |
| Избранное и «Не интересно» | `GET /api/users/{me}/{favorites\|dismissed}`, `PUT/DELETE /api/users/{me}/{favorites\|dismissed}/{event_id}` |
| Список друзей | `GET /api/users/{id}/friends` |
| Поиск друзей и запросов | `GET /api/users/{me}/friends/search?q=…`, `GET /api/users/{me}/friends/requests?direction=incoming` |
| Состояние дружбы, заявка, ответ, удаление | `GET/PUT/PATCH/DELETE /api/users/{me}/friends/{friend_id}`. Для `PATCH` тело `{accept}` |
| Отправленные приглашения | `GET /api/events/{event_id}/invitations?actor_id={me}` |
| Пригласить | `POST /api/events/{event_id}/invitations` с `{actor_id: me, invitee_id, message?}` |
| Входящие приглашения | `GET /api/users/{me}/invitations` |
| Ответить или отозвать приглашение | `PATCH /api/invitations/{id}` с `{user_id: me, accept}`; `DELETE /api/invitations/{id}?actor_id={me}` |
| Уведомления в приложении | `GET /api/users/{me}/notifications?unread_only=true`, `PUT /api/users/{me}/notifications/{id}/read` |

Личные списки, у которых в OpenAPI есть `offset` и `limit`,
используют смещение. Запрашивайте следующую порцию после полной предыдущей
страницы. После потери доступа к событию оно скрывается из личных списков
и уведомлений. После удаления события получатель с правом просмотра сохраняет
уведомление об отмене. Уведомления доступны через HTTP при открытии или
обновлении экрана.

### Изображения

1. Получите `GET /api/media/config` и проверьте размер и формат.
2. Отправьте `POST /api/media?user_id={me}&filename=photo.jpg` с Bearer и
   `Content-Type: application/octet-stream`. Тело содержит исходные байты
   JPEG, PNG или WebP.
3. Используйте `id` ответа как `media_id` в
   `PUT /api/users/{me}/avatar` или
   `PUT /api/events/{event_id}/cover?actor_id={me}`. Для снятия отправьте
   `{"media_id":null}`.
4. Загрузите полученный `content_url` с того же origin. Хранилище и его
   адрес приложению не нужны.

## Ошибки

| HTTP | Поведение клиента |
| --- | --- |
| `401` | Для запроса с access обновить сессию и повторить один раз. Для login/refresh разобрать ошибку на месте. |
| `403` | Показать ошибку прав и не выполнять refresh. |
| `404` | Ресурс отсутствует или скрыт от текущего пользователя. При первом входе `404` профиля означает, что требуется заполнение. |
| `409` | Обновить актуальное состояние перед новым действием. Для discovery запросить первую страницу. |
| `413`, `415`, `422` | Показать ограничение загрузки, неподдерживаемый тип или ошибки формы. |
| `502`, `503`, таймаут | Сохранить вход. Дать возможность повторить запрос после восстановления связи. |

Проверяйте HTTP-статус. `detail` обычно строка, при валидации может быть
массивом ошибок. Прокси иногда возвращает ответ без JSON, например при
слишком большой загрузке. Ответ `204` не содержит тела. Для диагностики
сохраняйте `X-Request-ID` из ответа, исключая пароли, заголовок Authorization
и токены из журналов.

Если результат изменяющего запроса неизвестен из-за таймаута, перечитайте
соответствующий ресурс или список перед повтором. Повтор после `401` уместен,
поскольку проверка сессии выполняется до записи данных.
