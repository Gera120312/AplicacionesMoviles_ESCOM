"""Pruebas del backend con el cliente de pruebas de Flask.

Ejecutar desde Practica5/backend:
    pip install -r requirements.txt pytest
    python -m pytest -q
"""

import os
import sys
import tempfile

import pytest

_DB = os.path.join(tempfile.mkdtemp(), "test.db")
os.environ.update({
    "SECRET_KEY": "solo-para-pruebas",
    "DATABASE_URL": f"sqlite:///{_DB}",
    "ADMIN_USERNAMES": "admin",
    "ADMIN_EMAILS": "jefa@example.com",
    "GOOGLE_CLIENT_IDS": "web-client.apps.googleusercontent.com",
})
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import app as backend  # noqa: E402


@pytest.fixture()
def client():
    with backend.app.app_context():
        backend.db.drop_all()
        backend.init_db()
    return backend.app.test_client()


def register_and_login(client, username, password="secreto123"):
    assert client.post("/register", json={"username": username, "password": password}).status_code == 201
    resp = client.post("/login", json={"username": username, "password": password})
    assert resp.status_code == 200
    return {"Authorization": f"Bearer {resp.get_json()['token']}"}


def test_crud_completo(client):
    h = register_and_login(client, "ana")
    created = client.post("/products", json={"name": "Lápiz", "quantity": 3, "price": 5.5}, headers=h)
    assert created.status_code == 201
    pid = created.get_json()["product_id"]
    assert client.put(f"/products/{pid}", json={"quantity": 10}, headers=h).status_code == 200
    items = client.get("/products", headers=h).get_json()["products"]
    assert items == [{"id": pid, "name": "Lápiz", "quantity": 10, "price": 5.5}]
    assert client.delete(f"/products/{pid}", headers=h).status_code == 200
    assert client.get("/products", headers=h).get_json()["products"] == []


def test_idempotencia_evita_duplicados(client):
    h = {**register_and_login(client, "ana"), "Idempotency-Key": "create:-123"}
    body = {"name": "Goma", "quantity": 1, "price": 2}
    first = client.post("/products", json=body, headers=h)
    retry = client.post("/products", json=body, headers=h)
    assert first.status_code == 201 and retry.status_code == 200
    assert first.get_json()["product_id"] == retry.get_json()["product_id"]
    auth = {"Authorization": h["Authorization"]}
    assert len(client.get("/products", headers=auth).get_json()["products"]) == 1


def test_datos_separados_por_usuario(client):
    ana = register_and_login(client, "ana")
    beto = register_and_login(client, "beto")
    pid = client.post("/products", json={"name": "X", "quantity": 1, "price": 1}, headers=ana).get_json()["product_id"]
    assert client.put(f"/products/{pid}", json={"quantity": 0}, headers=beto).status_code == 404
    assert client.delete(f"/products/{pid}", headers=beto).status_code == 404
    client.post("/favorites", json={"work_key": "/works/OL1W", "title": "Dune"}, headers=ana)
    assert client.get("/favorites", headers=beto).get_json()["favorites"] == []


def test_admin_autorizado_y_denegado(client):
    normal = register_and_login(client, "ana")
    admin = register_and_login(client, "admin")
    client.post("/history", json={"query": "dune"}, headers=normal)
    assert client.get("/admin/users", headers=normal).status_code == 403
    users = client.get("/admin/users", headers=admin).get_json()["users"]
    ana_id = next(u["id"] for u in users if u["username"] == "ana")
    hist = client.get(f"/admin/users/{ana_id}/history", headers=admin).get_json()["history"]
    assert [h["query"] for h in hist] == ["dune"]
    assert client.get(f"/admin/users/{ana_id}/favorites", headers=normal).status_code == 403


def test_errores_controlados(client):
    h = register_and_login(client, "ana")
    assert client.get("/products").status_code == 401
    assert client.get("/products", headers={"Authorization": "Bearer basura"}).status_code == 401
    bad = client.post("/products", data="no-json", headers={**h, "Content-Type": "application/json"})
    assert bad.status_code == 400
    assert client.post("/products", json={"name": "", "quantity": -1}, headers=h).status_code == 400


def test_google_login_crea_y_reutiliza_cuenta(client, monkeypatch):
    claims = {"iss": "https://accounts.google.com", "sub": "1234567890",
              "email": "Jefa@Example.com", "email_verified": True}
    monkeypatch.setattr(backend, "verify_google_id_token", lambda raw: claims)
    first = client.post("/auth/google", json={"id_token": "token-falso"})
    assert first.status_code == 200
    data = first.get_json()
    assert data["username"] == "jefa" and data["is_admin"] is True
    again = client.post("/auth/google", json={"id_token": "token-falso"}).get_json()
    assert again["username"] == "jefa"
    me = client.get("/me", headers={"Authorization": f"Bearer {again['token']}"}).get_json()
    assert me["provider"] == "google"


def test_google_token_invalido(client, monkeypatch):
    def reject(raw):
        raise ValueError("firma inválida")

    monkeypatch.setattr(backend, "verify_google_id_token", reject)
    assert client.post("/auth/google", json={"id_token": "x"}).status_code == 401
    assert client.post("/auth/google", json={}).status_code == 400


def test_google_correo_no_verificado(client, monkeypatch):
    monkeypatch.setattr(backend, "verify_google_id_token",
                        lambda raw: {"sub": "1", "email": "a@b.com", "email_verified": False})
    assert client.post("/auth/google", json={"id_token": "x"}).status_code == 401


def test_historial_respeta_hora_del_cliente(client):
    h = register_and_login(client, "ana")
    from datetime import datetime, timedelta, timezone
    now = datetime.now(timezone.utc)
    # Búsquedas hechas sin conexión que llegan al servidor en otro orden.
    client.post("/history", json={"query": "reciente", "searched_at": now.isoformat()}, headers=h)
    client.post("/history", json={"query": "vieja",
                                  "searched_at": (now - timedelta(hours=1)).isoformat().replace("+00:00", "Z")}, headers=h)
    client.post("/history", json={"query": "futuro", "searched_at": "2999-01-01T00:00:00Z"}, headers=h)
    terms = [r["query"] for r in client.get("/history", headers=h).get_json()["history"]]
    assert terms.index("reciente") < terms.index("vieja")
    # Un reenvío atrasado de "reciente" no la vuelve más vieja.
    client.post("/history", json={"query": "reciente",
                                  "searched_at": (now - timedelta(days=2)).isoformat()}, headers=h)
    terms = [r["query"] for r in client.get("/history", headers=h).get_json()["history"]]
    assert terms.index("reciente") < terms.index("vieja")
