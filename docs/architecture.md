# Архитектура проекта

## Компоненты

```mermaid
flowchart LR
  subgraph Client[Flutter client: mobile/lib]
    MobileEntry[main.dart] --> App[app.dart]
    App --> Home[screens/workspace_home_screen.dart]
    Home --> Auth[screens/auth_screen.dart]
    Home --> ProjectUI[screens/project_screen.dart]
    Auth --> ApiClient[services/api_service.dart]
    Home --> ApiClient
    ProjectUI --> ApiClient
    ApiClient --> DTO[models/workspace_models.dart]
  end

  ApiClient -->|HTTPS in production / HTTP localhost in dev| BackendMain

  subgraph Server[FastAPI backend: backend/app]
    BackendMain[main.py] --> AuthRoutes[routes/auth.py]
    BackendMain --> GroupRoutes[routes/groups.py]
    BackendMain --> ProjectRoutes[routes/projects.py]
    BackendMain --> TaskRoutes[routes/tasks.py]
    AuthRoutes --> Security[security.py]
    GroupRoutes --> Guards[dependencies.py]
    ProjectRoutes --> Guards
    TaskRoutes --> Guards
    AuthRoutes --> Schemas[schemas.py]
    GroupRoutes --> Schemas
    ProjectRoutes --> Schemas
    TaskRoutes --> Schemas
    AuthRoutes --> Models[models.py]
    GroupRoutes --> Models
    ProjectRoutes --> Models
    TaskRoutes --> Models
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
| Участники, приглашения и роли | `mobile/lib/screens/workspace_home_screen.dart`, `backend/app/routes/groups.py` |
| Проекты и состав проекта | `mobile/lib/screens/workspace_home_screen.dart`, `mobile/lib/screens/project_screen.dart`, `backend/app/routes/projects.py` |
| Карточки задач и операции | `mobile/lib/screens/project_screen.dart`, `backend/app/routes/tasks.py` |
| Контракты JSON | `mobile/lib/models/workspace_models.dart`, `mobile/lib/services/api_service.dart`, `backend/app/schemas.py` |
| Таблицы и доступ к БД | `backend/app/models.py`, `backend/app/database.py` |

## Правила доступа

- Создатель группы получает `is_admin=true`; администратор имеет полный доступ независимо от пользовательской роли.
- Роли группы получают только фиксированные разрешения: `task.create`, `task.edit`, `task.delete`.
- Участник проекта видит задачи проекта; добавить или убрать участника проекта может администратор группы.
- Backend повторно проверяет каждое право. Скрытие кнопок во Flutter служит только подсказкой интерфейсу и не является защитой.
- Удалить участника из группы может только администратор. Участники проектов после удаления из группы очищаются.

SQLite и автоматическое создание таблиц предназначены для начальной разработки. Перед развёртыванием потребуются миграции, HTTPS, production-секрет и ограниченный список CORS origins.