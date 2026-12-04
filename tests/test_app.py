import pytest
from fastapi.testclient import TestClient

from app.config import ConfigError, load_settings
from app.main import create_app
from app.security import check_password

GOOD_KEY = "x" * 40
WEAK_SHORT = "Beshbarmak#202"  # 14 chars, has symbol -> too short
WEAK_NO_SYMBOL = "Beshbarmak20260"  # 15 chars, no symbol
STRONG = "Beshbarmak#2026"  # 15 chars, upper, lower, digit, symbol


@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.setenv("SECRET_KEY", GOOD_KEY)
    monkeypatch.setenv("DB_URL", "sqlite://")
    monkeypatch.setenv("STORAGE_BACKEND", "local")
    monkeypatch.setenv("BUCKET", str(tmp_path / "uploads"))
    monkeypatch.setenv("APP_OWNER", "Test Student 123")
    with TestClient(create_app()) as c:
        yield c


def test_health_and_ready(client):
    assert client.get("/healthz").json() == {"status": "ok"}
    r = client.get("/readyz")
    assert r.status_code == 200
    assert r.json()["checks"] == {"db": True, "storage": True}


def test_home_and_info_show_owner(client):
    assert "Test Student 123" in client.get("/").text
    info = client.get("/info").json()
    assert info["owner"] == "Test Student 123"
    assert info["db_engine"] == "sqlite"


def test_recipes_crud(client):
    r = client.post("/api/recipes", json={"title": "Lab 1", "description": "docker"})
    assert r.status_code == 201
    recipe_id = r.json()["id"]
    assert client.get(f"/api/recipes/{recipe_id}").json()["title"] == "Lab 1"
    r = client.put(f"/api/recipes/{recipe_id}", json={"title": "Lab 1 v2"})
    assert r.json()["title"] == "Lab 1 v2"
    assert len(client.get("/api/recipes").json()) == 1
    assert client.delete(f"/api/recipes/{recipe_id}").status_code == 204
    assert client.get(f"/api/recipes/{recipe_id}").status_code == 404


def test_attachment_roundtrip(client):
    recipe_id = client.post("/api/recipes", json={"title": "with file"}).json()["id"]
    r = client.post(f"/api/recipes/{recipe_id}/attachment", files={"file": ("a.txt", b"hello", "text/plain")})
    assert r.json()["attachment_name"] == "a.txt"
    assert client.get(f"/api/recipes/{recipe_id}/attachment").content == b"hello"


def test_metrics(client):
    client.post("/api/recipes", json={"title": "m"})
    body = client.get("/metrics").text
    assert "http_requests_total" in body
    assert "recipes_total 1.0" in body
    assert "db_up 1.0" in body


def test_password_checker(client):
    weak = client.post("/api/admin/check-password", json={"password": "password"}).json()
    assert weak["ok"] is False
    assert weak["rules"]["not_common"] is False
    assert weak["min_length"] == 15
    assert weak["require_symbol"] is True

    short = check_password(WEAK_SHORT)
    assert short["rules"]["min_length"] is False
    assert short["ok"] is False

    no_symbol = check_password(WEAK_NO_SYMBOL)
    assert no_symbol["rules"]["has_symbol"] is False
    assert no_symbol["ok"] is False

    assert check_password(STRONG)["ok"] is True


def test_secret_key_required(monkeypatch):
    monkeypatch.setenv("DB_URL", "sqlite://")
    monkeypatch.setenv("SECRET_KEY", "too-short")
    with pytest.raises(ConfigError):
        load_settings()


def test_secrets_from_files(tmp_path, monkeypatch):
    (tmp_path / "key").write_text(GOOD_KEY + "\n")
    (tmp_path / "pw").write_text("p@ss/word")
    monkeypatch.delenv("SECRET_KEY", raising=False)
    monkeypatch.setenv("SECRET_KEY_FILE", str(tmp_path / "key"))
    monkeypatch.setenv("DB_PASSWORD_FILE", str(tmp_path / "pw"))
    monkeypatch.setenv("DB_URL", "postgresql+psycopg://app_rw:${DB_PASSWORD}@db:5432/campus")
    s = load_settings()
    assert s.secret_key == GOOD_KEY
    assert s.db_url == "postgresql+psycopg://app_rw:p%40ss%2Fword@db:5432/campus"
    assert s.db_engine == "postgresql"


def test_recipe_fields(client):
    r = client.post(
        "/api/recipes",
        json={
            "title": "Beshbarmak",
            "description": "Kazakh national dish with horse meat",
            "ingredients": "horse meat, boiled potatoes, onions, water",
            "cook_time_minutes": 210,
            "servings": 5,
        },
    )

    assert r.status_code == 201
    recipe_id = r.json()["id"]

    got = client.get(f"/api/recipes/{recipe_id}").json()
    assert got["servings"] == 5
    assert got["cook_time_minutes"] == 210


def test_recipe_validation(client):
    zero_servings_recipe = client.post(
        "/api/recipes",
        json={
            "title": "Beshbarmak",
            "description": "Kazakh national dish with horse meat",
            "ingredients": "horse meat, boiled potatoes, onions, water",
            "cook_time_minutes": 20,
            "servings": 0,
        },
    )

    assert zero_servings_recipe.status_code == 422

    greater_cooking_time = client.post(
        "/api/recipes",
        json={
            "title": "Beshbarmak",
            "description": "Kazakh national dish with horse meat",
            "ingredients": "horse meat, boiled potatoes, onions, water",
            "cook_time_minutes": 4444,
            "servings": 2,
        },
    )

    assert greater_cooking_time.status_code == 422


def test_password_symbol_optional(tmp_path, monkeypatch):
    monkeypatch.setenv("SECRET_KEY", GOOD_KEY)
    monkeypatch.setenv("DB_URL", "sqlite://")
    monkeypatch.setenv("STORAGE_BACKEND", "local")
    monkeypatch.setenv("BUCKET", str(tmp_path / "uploads"))
    monkeypatch.setenv("PASSWORD_REQUIRE_SYMBOL", "false")
    with TestClient(create_app()) as c:
        r = c.post("/api/admin/check-password", json={"password": WEAK_NO_SYMBOL}).json()
    assert r["require_symbol"] is False
    assert r["rules"]["has_symbol"] is False
    assert r["ok"] is True


def test_require_symbol_env_parsing(monkeypatch):
    monkeypatch.setenv("SECRET_KEY", GOOD_KEY)
    monkeypatch.setenv("DB_URL", "sqlite://")
    cases = [("", True), ("true", True), ("YES", True), ("1", True), ("false", False), ("0", False)]
    for value, expected in cases:
        monkeypatch.setenv("PASSWORD_REQUIRE_SYMBOL", value)
        assert load_settings().password_require_symbol is expected
