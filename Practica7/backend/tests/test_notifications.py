"""Lógica de destinatarios y envío con dobles de prueba (sin Firebase ni red)."""

import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from notifications import (  # noqa: E402
    AlmacenMemoria, EmisorFalso, ErrorEnvio, ResultadoToken, procesar_envio, validar_solicitud,
)

AHORA = "2026-11-29T18:00:00+00:00"


@pytest.fixture()
def almacen():
    a = AlmacenMemoria()
    a.usuarios = {"ana": {"displayName": "Ana"}, "beto": {"displayName": "Beto"},
                  "carla": {"displayName": "Carla"}}
    a.dispositivos = {
        "d-ana-1": {"uid": "ana", "token": "tok-ana-1", "platform": "android"},
        "d-ana-2": {"uid": "ana", "token": "tok-ana-2", "platform": "ios"},
        "d-beto": {"uid": "beto", "token": "tok-beto", "platform": "android"},
    }
    return a


def solicitud(**cambios):
    base = {"id": "aviso-0001", "title": "Junta", "body": "Mañana a las 10", "mode": "uno",
            "recipients": ["ana"]}
    base.update(cambios)
    return base


def test_uno_envia_a_todos_los_dispositivos_del_destinatario(almacen):
    emisor = EmisorFalso()
    r = procesar_envio(almacen, emisor, "admin", solicitud(), AHORA)
    assert [t for t, _ in emisor.enviados] == ["tok-ana-1", "tok-ana-2"]
    assert r["summary"] == {"aceptadas": 1, "sin_dispositivos": 0, "fallidas": 0}
    assert almacen.bandejas["ana"]["aviso-0001"]["readAt"] is None
    # La carga de datos sólo lleva identificadores, no el contenido.
    assert emisor.enviados[0][1] == {"tipo": "aviso", "nid": "aviso-0001", "uid": "ana"}


def test_varios_y_sin_dispositivos(almacen):
    r = procesar_envio(almacen, EmisorFalso(), "admin",
                       solicitud(mode="varios", recipients=["beto", "carla", "beto"]), AHORA)
    estados = {e["uid"]: e["status"] for e in r["deliveries"]}
    assert estados == {"beto": "aceptada", "carla": "sin_dispositivos"}
    # Aunque no tenga dispositivos, el aviso queda en su historial.
    assert "aviso-0001" in almacen.bandejas["carla"]


def test_todos_resuelve_el_conjunto_autorizado(almacen):
    r = procesar_envio(almacen, EmisorFalso(), "admin", solicitud(mode="todos", recipients=[]), AHORA)
    assert sorted(e["uid"] for e in r["deliveries"]) == ["ana", "beto", "carla"]
    assert almacen.notificaciones["aviso-0001"]["recipients"] == ["ana", "beto", "carla"]


def test_reintento_no_duplica(almacen):
    emisor = EmisorFalso()
    primero = procesar_envio(almacen, emisor, "admin", solicitud(mode="todos", recipients=[]), AHORA)
    enviados = len(emisor.enviados)
    segundo = procesar_envio(almacen, emisor, "admin", solicitud(mode="todos", recipients=[]), AHORA)
    assert primero["reintento"] is False and segundo["reintento"] is True
    assert len(emisor.enviados) == enviados  # ningún push repetido
    assert segundo["omitidos"] == 3


def test_reintento_solo_reenvia_lo_fallido(almacen):
    emisor = EmisorFalso({"tok-beto": ResultadoToken(ok=False, codigo="UNAVAILABLE")})
    r = procesar_envio(almacen, emisor, "admin", solicitud(mode="varios", recipients=["ana", "beto"]), AHORA)
    assert r["status"] == "parcial"
    emisor.respuestas.clear()
    emisor.enviados.clear()
    r2 = procesar_envio(almacen, emisor, "admin", solicitud(mode="varios", recipients=["ana", "beto"]), AHORA)
    assert [t for t, _ in emisor.enviados] == ["tok-beto"]
    assert r2["status"] == "completada"
    assert almacen.entregas[("aviso-0001", "beto")]["intentos"] == 2


def test_mismo_id_con_otro_contenido_es_conflicto(almacen):
    procesar_envio(almacen, EmisorFalso(), "admin", solicitud(), AHORA)
    with pytest.raises(ErrorEnvio) as e:
        procesar_envio(almacen, EmisorFalso(), "admin", solicitud(body="Otro texto"), AHORA)
    assert e.value.status == 409


def test_token_invalido_se_elimina(almacen):
    emisor = EmisorFalso({"tok-ana-1": ResultadoToken(ok=False, codigo="UNREGISTERED", invalido=True)})
    r = procesar_envio(almacen, emisor, "admin", solicitud(), AHORA)
    assert "d-ana-1" not in almacen.dispositivos
    assert r["deliveries"][0]["status"] == "aceptada"  # el otro dispositivo sí recibió


def test_todos_los_tokens_invalidos_queda_sin_dispositivos(almacen):
    emisor = EmisorFalso({"tok-beto": ResultadoToken(ok=False, codigo="UNREGISTERED", invalido=True)})
    r = procesar_envio(almacen, emisor, "admin", solicitud(recipients=["beto"]), AHORA)
    assert r["deliveries"][0]["status"] == "sin_dispositivos"
    assert almacen.dispositivos_de("beto") == []


def test_reintento_no_borra_lectura(almacen):
    emisor = EmisorFalso({"tok-beto": ResultadoToken(ok=False, codigo="UNAVAILABLE")})
    procesar_envio(almacen, emisor, "admin", solicitud(recipients=["beto"]), AHORA)
    almacen.bandejas["beto"]["aviso-0001"]["readAt"] = "2026-11-29T18:01:00+00:00"
    emisor.respuestas.clear()
    procesar_envio(almacen, emisor, "admin", solicitud(recipients=["beto"]), AHORA)
    assert almacen.bandejas["beto"]["aviso-0001"]["readAt"] is not None


@pytest.mark.parametrize("cambios, mensaje", [
    ({"id": "corto"}, "id"),
    ({"id": "con espacios 123"}, "id"),
    ({"title": ""}, "título"),
    ({"title": "x" * 81}, "título"),
    ({"body": "x" * 501}, "cuerpo"),
    ({"mode": "algunos"}, "mode"),
    ({"recipients": ["ana", "beto"]}, "uno"),
    ({"mode": "varios", "recipients": ["ana"]}, "varios"),
    ({"mode": "todos", "recipients": ["ana"]}, "todos"),
    ({"recipients": [3]}, "recipients"),
])
def test_validaciones(cambios, mensaje):
    with pytest.raises(ErrorEnvio) as e:
        validar_solicitud(solicitud(**cambios))
    assert e.value.status == 400 and mensaje in e.value.mensaje


def test_destinatario_no_autorizado(almacen):
    with pytest.raises(ErrorEnvio) as e:
        procesar_envio(almacen, EmisorFalso(), "admin", solicitud(recipients=["intruso"]), AHORA)
    assert "intruso" in e.value.mensaje
    assert almacen.notificaciones == {}


def test_otro_admin_no_reutiliza_el_id(almacen):
    procesar_envio(almacen, EmisorFalso(), "admin", solicitud(), AHORA)
    with pytest.raises(ErrorEnvio) as e:
        procesar_envio(almacen, EmisorFalso(), "otro-admin", solicitud(), AHORA)
    assert e.value.status == 409
