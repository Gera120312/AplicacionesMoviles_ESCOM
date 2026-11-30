"""Pruebas de la API con el cliente de pruebas de Flask.

La verificación del ID token de Firebase se sustituye por un doble que traduce tokens de prueba
a claims; el almacén y el emisor de notificaciones son los dobles en memoria.

    pip install -r requirements.txt pytest
    python -m pytest -q
"""

import os
import sys
import tempfile

import pytest

_DB = os.path.join(tempfile.mkdtemp(), "test.db")
os.environ["DATABASE_URL"] = f"sqlite:///{_DB}"
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import app as backend  # noqa: E402
from notifications import AlmacenMemoria, EmisorFalso  # noqa: E402

TOKENS = {
    "tok-ana": {"uid": "uid-ana", "email": "ana@example.com"},
    "tok-beto": {"uid": "uid-beto", "email": "beto@example.com"},
    "tok-admin": {"uid": "uid-admin", "email": "jefa@example.com", "admin": True},
    # Un cliente no puede fabricar el claim: este token "dice" admin como texto, no como true.
    "tok-falso-admin": {"uid": "uid-ana", "admin": "true"},
}


class AlmacenApi(AlmacenMemoria):
    """Añade las operaciones de dispositivos que usa la API."""

    def registrar_dispositivo(self, uid, token, plataforma, ahora):
        did = f"d-{token}"
        self.dispositivos[did] = {"uid": uid, "token": token, "platform": plataforma, "updatedAt": ahora}
        return did

    def quitar_dispositivo(self, uid, token):
        did = f"d-{token}"
        if self.dispositivos.get(did, {}).get("uid") == uid:
            del self.dispositivos[did]
            return True
        return False

    def resumen_destinatarios(self):
        return [{"uid": u["uid"], "displayName": u["displayName"],
                 "devices": len(self.dispositivos_de(u["uid"]))} for u in self.usuarios_autorizados()]


def fake_verify(raw):
    if raw not in TOKENS:
        raise ValueError("Token de Firebase inválido o expirado")
    return dict(TOKENS[raw])


@pytest.fixture()
def client(monkeypatch):
    monkeypatch.setattr(backend, "verify_token", fake_verify)
    store = AlmacenApi()
    store.usuarios = {"uid-ana": {"displayName": "Ana"}, "uid-beto": {"displayName": "Beto"}}
    backend.app.config["NOTIF_STORE"] = store
    backend.app.config["NOTIF_SENDER"] = EmisorFalso()
    with backend.app.app_context():
        backend.db.drop_all()
        backend.db.create_all()
    c = backend.app.test_client()
    c.store = store
    return c


def h(token):
    return {"Authorization": f"Bearer {token}"}


TOKEN_FCM = "f" * 40


def test_sin_token_o_token_invalido(client):
    assert client.get("/products").status_code == 401
    assert client.get("/products", headers=h("inventado")).status_code == 401


def test_me_usa_el_uid_validado(client):
    data = client.get("/me", headers=h("tok-ana")).get_json()
    assert data == {"uid": "uid-ana", "username": "ana@example.com", "is_admin": False}
    assert client.get("/me", headers=h("tok-admin")).get_json()["is_admin"] is True


def test_datos_separados_por_uid(client):
    pid = client.post("/products", json={"name": "Lápiz", "quantity": 1, "price": 2},
                      headers=h("tok-ana")).get_json()["product_id"]
    assert client.get("/products", headers=h("tok-beto")).get_json()["products"] == []
    assert client.put(f"/products/{pid}", json={"quantity": 9}, headers=h("tok-beto")).status_code == 404
    assert client.delete(f"/products/{pid}", headers=h("tok-beto")).status_code == 404


def test_idempotencia_de_productos(client):
    hh = {**h("tok-ana"), "Idempotency-Key": "create:-1"}
    body = {"name": "Goma", "quantity": 1, "price": 2}
    a = client.post("/products", json=body, headers=hh)
    b = client.post("/products", json=body, headers=hh)
    assert (a.status_code, b.status_code) == (201, 200)
    assert a.get_json()["product_id"] == b.get_json()["product_id"]


def test_endpoints_admin_rechazan_usuario_normal(client):
    for ruta in ("/admin/recipients", "/admin/users", "/admin/notifications/abc12345"):
        assert client.get(ruta, headers=h("tok-ana")).status_code == 403
    r = client.post("/admin/notifications", headers=h("tok-ana"),
                    json={"id": "aviso-0001", "title": "x", "body": "y", "mode": "todos"})
    assert r.status_code == 403
    assert client.store.notificaciones == {}


def test_claim_admin_debe_ser_booleano(client):
    assert client.get("/admin/recipients", headers=h("tok-falso-admin")).status_code == 403


def test_dispositivos_por_cuenta_y_cambio_de_cuenta(client):
    assert client.post("/devices", json={"token": TOKEN_FCM, "platform": "android"},
                       headers=h("tok-ana")).status_code == 200
    assert client.store.dispositivos_de("uid-ana")
    # Otra cuenta en el mismo teléfono registra el mismo token: la anterior deja de recibir.
    client.post("/devices", json={"token": TOKEN_FCM, "platform": "android"}, headers=h("tok-beto"))
    assert client.store.dispositivos_de("uid-ana") == []
    assert len(client.store.dispositivos_de("uid-beto")) == 1
    # Ana no puede borrar el dispositivo de Beto.
    client.delete("/devices", json={"token": TOKEN_FCM}, headers=h("tok-ana"))
    assert len(client.store.dispositivos_de("uid-beto")) == 1
    client.delete("/devices", json={"token": TOKEN_FCM}, headers=h("tok-beto"))
    assert client.store.dispositivos_de("uid-beto") == []


def test_validacion_de_dispositivo(client):
    assert client.post("/devices", json={"token": "corto", "platform": "android"},
                       headers=h("tok-ana")).status_code == 400
    assert client.post("/devices", json={"token": TOKEN_FCM, "platform": "web"},
                       headers=h("tok-ana")).status_code == 400


def test_envio_admin_y_reintento(client):
    client.post("/devices", json={"token": TOKEN_FCM, "platform": "android"}, headers=h("tok-ana"))
    body = {"id": "aviso-0001", "title": "Junta", "body": "Mañana", "mode": "todos"}
    r1 = client.post("/admin/notifications", json=body, headers=h("tok-admin"))
    assert r1.status_code == 201
    assert r1.get_json()["summary"] == {"aceptadas": 1, "sin_dispositivos": 1, "fallidas": 0}
    r2 = client.post("/admin/notifications", json=body, headers=h("tok-admin"))
    assert r2.status_code == 200 and r2.get_json()["omitidos"] == 2
    assert len(client.application.config["NOTIF_SENDER"].enviados) == 1
    detalle = client.get("/admin/notifications/aviso-0001", headers=h("tok-admin")).get_json()
    assert {d["uid"]: d["status"] for d in detalle["deliveries"]} == {
        "uid-ana": "aceptada", "uid-beto": "sin_dispositivos"}
    assert "hash" not in detalle


def test_destinatarios_solo_muestra_lo_necesario(client):
    data = client.get("/admin/recipients", headers=h("tok-admin")).get_json()["recipients"]
    assert all(set(r) == {"uid", "displayName", "devices"} for r in data)


def test_envio_con_datos_invalidos(client):
    r = client.post("/admin/notifications", json={"id": "x"}, headers=h("tok-admin"))
    assert r.status_code == 400
