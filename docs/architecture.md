# Архитектура проекта

## Компоненты

```mermaid
flowchart LR
  subgraph Client[Flutter client: mobile/lib]
    MobileEntry[main.dart] --> App[app.dart]
    App --> Home[screens/workspace_home_screen.dart]
    Home --> Auth[screens/auth_screen.dart]
    Home --> ProjectUI[screens/project_screen.dart]
    ProjectUI --> ChatUI[screens/task_chat_sheet.dart]
    Auth --> ApiClient[services/api_service.dart]
    Home --> ApiClient
    ProjectUI --> ApiClient
    ChatUI --> ApiClient
    ApiClient --> DTO[models/workspace_models.dart]
  end

  ApiClient -->|HTTPS in production / HTTP localhost in dev| BackendMain

  subgraph Server[FastAPI backend: backend/app]
    BackendMain[main.py] --> AuthRoutes[routes/auth.py]
    BackendMain --> GroupRoutes[routes/groups.py]
    BackendMain --> ProjectRoutes[routes/projects.py]
    BackendMain --> TaskRoutes[routes/tasks.py]
    BackendMain --> NotificationRoutes[routes/notifications.py]
    AuthRoutes --> Security[security.py]
    GroupRoutes --> Guards[dependencies.py]
    ProjectRoutes --> Guards
    TaskRoutes --> Guards
    AuthRoutes --> Schemas[schemas.py]
    GroupRoutes --> Schemas
    ProjectRoutes --> Schemas
    TaskRoutes --> Schemas
    NotificationRoutes --> Schemas
    AuthRoutes --> Models[models.py]
    GroupRoutes --> Models
    ProjectRoutes --> Models
    TaskRoutes --> Models
    NotificationRoutes --> Models
    Models --> DB[database.py]
  end

  DB --> SQLite[(office_task_tracker.db)]
```

## Поток действий

```mermaid
sequenceDiagram
  actor U as Пользователь
  participant F as Flutter UI
  participant C as ApiService
  participant R as FastAPI route
  participant G as Authorization guard
  participant D as SQLite

  U->>F: Создать роль / проект / задачу
  F->>C: Вызов метода API
  C->>R: HTTP + Bearer token + JSON
  R->>G: Проверка пользователя, группы и разрешения
  G->>D: Чтение членства и роли
  D-->>G: Администратор или permission IDs
  G-->>R: Разрешить или вернуть 403
  R->>D: Сохранить изменение
  R->>D: Записать событие уведомления
  D-->>R: Созданная запись
  R-->>C: JSON-ответ
  C-->>F: Типизированная модель
  F-->>U: Обновлённый экран
```

## Файлы, которые меняем для функций

| Область | Основные файлы |
| --- | --- |
| Навигация и список групп | `mobile/lib/screens/workspace_home_screen.dart` |
| Регистрация и вход | `mobile/lib/screens/auth_screen.dart`, `backend/app/routes/auth.py`, `backend/app/security.py` |
| Участники, приглашения и роли | `mobile/lib/screens/workspace_home_screen.dart`, `mobile/lib/screens/member_profile_screen.dart`, `backend/app/routes/groups.py` |
| Проекты и состав проекта | `mobile/lib/screens/workspace_home_screen.dart`, `mobile/lib/screens/project_screen.dart`, `backend/app/routes/projects.py` |
| Карточки задач и операции | `mobile/lib/screens/project_screen.dart`, `backend/app/routes/tasks.py` |
| Чат задачи | `mobile/lib/screens/task_chat_sheet.dart`, `backend/app/routes/tasks.py`, `backend/app/models.py` |
| Уведомления | `mobile/lib/screens/workspace_home_screen.dart`, `backend/app/routes/notifications.py`, `backend/app/notifications.py` |
| Профиль и пароль | `mobile/lib/screens/workspace_home_screen.dart`, `mobile/lib/services/api_service.dart`, `backend/app/routes/auth.py` |
| Контракты JSON | `mobile/lib/models/workspace_models.dart`, `mobile/lib/services/api_service.dart`, `backend/app/schemas.py` |
| Таблицы и доступ к БД | `backend/app/models.py`, `backend/app/database.py` |

## Правила доступа

- Создатель группы получает `is_admin=true`; администратор имеет полный доступ независимо от пользовательской роли.
- Роли группы получают только фиксированные разрешения: `task.create`, `task.edit`, `task.delete`, `group.invite`. Приглашать участников могут администраторы и участники с разрешением `group.invite`.
- ID для приглашения имеет формат `USR-XXXXXXXX` (восемь шестнадцатеричных символов); телефон профиля хранится в формате `+7 (000)-000-00-00`.
- Участник проекта видит задачи проекта; добавить или убрать участника проекта может администратор группы.
- Backend повторно проверяет каждое право. Скрытие кнопок во Flutter служит только подсказкой интерфейсу и не является защитой.
- Удалить участника из группы может только администратор. Участники проектов после удаления из группы очищаются.
- Задачи доступны только автору и назначенному исполнителю; чат задачи доступен тем же двум участникам.
- Исполнитель отправляет задачу на проверку; только автор может закрыть её или вернуть в работу.
- Уведомления обновляются polling-запросом, пока приложение открыто. Push-уведомления APNs/FCM ещё не настроены.
- Уведомление можно удалить только после прочтения; сервер проверяет владельца записи.

SQLite и локальная schema-upgrade предназначены для начальной разработки. Перед развёртыванием потребуются Alembic-миграции, HTTPS, production-секрет и ограниченный список CORS origins.