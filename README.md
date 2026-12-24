# Смена

Приложение для рабочих групп, проектов и задач. Flutter-клиент работает на iOS и Web; FastAPI API хранит общие данные в SQLite и проверяет права доступа.

## Запуск backend

```sh
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
SECRET_KEY="replace-with-a-random-secret-at-least-32-characters" uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Swagger UI доступен по адресу `http://localhost:8000/docs`. Локальная база создаётся в `backend/office_task_tracker.db`.

Профиль, группы, роли, проекты, задачи, чат и уведомления хранятся на сервере. Пока приложение открыто, Flutter обновляет список уведомлений примерно каждые 15 секунд, а чат — каждые 5 секунд. Системные push-уведомления для приложения в фоне пока не настроены.

## Запуск Flutter

В отдельном терминале из `mobile/`:

```sh
flutter pub get
flutter run -d web-server --web-port 8082 --dart-define=API_BASE_URL=http://localhost:8000
```

Для iPhone Simulator используй тот же API-адрес:

```sh
flutter run -d "iPhone 18 Pro" --dart-define=API_BASE_URL=http://localhost:8000
```

Backend должен быть запущен до входа или регистрации. Для браузера FastAPI разрешает локальные origins на портах 8080, 8081 и 8082. Перед публикацией задай собственный `SECRET_KEY`, HTTPS и production CORS origins.

## Проверки

```sh
(cd backend && .venv/bin/python -m unittest discover -s tests -v)
(cd mobile && flutter test)
```

## Архитектура

Подробная схема файлов, потоков запросов и прав находится в [docs/architecture.md](docs/architecture.md).
