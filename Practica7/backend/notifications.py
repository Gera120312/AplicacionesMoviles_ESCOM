"""Lógica de envío de notificaciones (Práctica 7, nueva).

No depende de Flask ni de Firebase: recibe un *almacén* y un *emisor*, de modo que las pruebas
usan dobles en memoria (`tests/test_notifications.py`) y producción usa Firestore + FCM
(`firebase_service.py`).

Reglas implementadas:
- La notificación tiene un ID estable generado por el cliente (`id`). Se guarda en el historial
  (`notifications/{id}` y la bandeja `users/{uid}/inbox/{id}`) antes de enviar el push.
- Un reintento con el mismo ID no duplica: los destinatarios ya aceptados por FCM se omiten.
  Si el contenido cambia con el mismo ID se responde 409.
- El resultado se registra por destinatario: `aceptada` (FCM aceptó al menos un token),
  `sin_dispositivos`, `fallida`. Aceptada por FCM no significa leída: la lectura la marca el
  usuario en su bandeja (`readAt`).
- Los tokens inválidos (desinstalación, token renovado, otro proyecto) se eliminan.
- La carga visible es genérica; el título y el cuerpo sólo se leen dentro de la app, desde la
  bandeja protegida por las reglas de Firestore.
"""

from __future__ import annotations

import hashlib
import json
import re
from dataclasses import dataclass, field
from typing import Protocol

MODOS = ("uno", "varios", "todos")
MAX_DESTINATARIOS = 500
FINALES = ("aceptada", "sin_dispositivos")
ID_VALIDO = re.compile(r"^[A-Za-z0-9_-]{8,64}$")

TITULO_VISIBLE = "Inventario P7"
CUERPO_VISIBLE = "Tienes un aviso nuevo. Ábrelo en la app para leerlo."


class ErrorEnvio(Exception):
    def __init__(self, status: int, mensaje: str):
        super().__init__(mensaje)
        self.status = status
        self.mensaje = mensaje


@dataclass
class ResultadoToken:
    ok: bool
    message_id: str | None = None
    codigo: str | None = None  # p. ej. UNREGISTERED, INVALID_ARGUMENT, UNAVAILABLE
    invalido: bool = False  # el token ya no sirve y debe borrarse


class Almacen(Protocol):
    def obtener_notificacion(self, nid: str) -> dict | None: ...
    def crear_notificacion(self, nid: str, doc: dict) -> bool: ...
    def actualizar_notificacion(self, nid: str, campos: dict) -> None: ...
    def obtener_entrega(self, nid: str, uid: str) -> dict | None: ...
    def guardar_entrega(self, nid: str, uid: str, doc: dict) -> None: ...
    def guardar_en_bandeja(self, uid: str, nid: str, doc: dict) -> None: ...
    def dispositivos_de(self, uid: str) -> list[dict]: ...
    def borrar_dispositivo(self, dispositivo_id: str) -> None: ...
    def usuarios_autorizados(self) -> list[dict]: ...


class Emisor(Protocol):
    def enviar(self, token: str, plataforma: str, datos: dict[str, str], nid: str) -> ResultadoToken: ...


@dataclass
class Solicitud:
    nid: str
    titulo: str
    cuerpo: str
    modo: str
    destinatarios: list[str] = field(default_factory=list)


def validar_solicitud(data: dict | None) -> Solicitud:
    if not isinstance(data, dict):
        raise ErrorEnvio(400, "JSON inválido")
    nid = data.get("id")
    titulo = data.get("title")
    cuerpo = data.get("body")
    modo = data.get("mode")
    destinatarios = data.get("recipients", [])
    if not isinstance(nid, str) or not ID_VALIDO.match(nid):
        raise ErrorEnvio(400, "id debe tener de 8 a 64 caracteres [A-Za-z0-9_-]")
    if not isinstance(titulo, str) or not (1 <= len(titulo.strip()) <= 80):
        raise ErrorEnvio(400, "El título debe tener entre 1 y 80 caracteres")
    if not isinstance(cuerpo, str) or not (1 <= len(cuerpo.strip()) <= 500):
        raise ErrorEnvio(400, "El cuerpo debe tener entre 1 y 500 caracteres")
    if modo not in MODOS:
        raise ErrorEnvio(400, "mode debe ser uno, varios o todos")
    if not isinstance(destinatarios, list) or not all(isinstance(u, str) and u for u in destinatarios):
        raise ErrorEnvio(400, "recipients debe ser una lista de UID")
    unicos = sorted(set(destinatarios))
    if modo == "uno" and len(unicos) != 1:
        raise ErrorEnvio(400, "El modo 'uno' requiere exactamente un destinatario")
    if modo == "varios" and not (2 <= len(unicos) <= MAX_DESTINATARIOS):
        raise ErrorEnvio(400, f"El modo 'varios' requiere de 2 a {MAX_DESTINATARIOS} destinatarios")
    if modo == "todos" and unicos:
        raise ErrorEnvio(400, "El modo 'todos' no lleva lista de destinatarios")
    return Solicitud(nid, titulo.strip(), cuerpo.strip(), modo, unicos)


def huella(sol: Solicitud) -> str:
    """Identifica el contenido: el mismo ID con otro contenido no es un reintento."""
    texto = json.dumps([sol.modo, sol.titulo, sol.cuerpo, sol.destinatarios], ensure_ascii=False)
    return hashlib.sha256(texto.encode("utf-8")).hexdigest()


def resolver_destinatarios(almacen: Almacen, sol: Solicitud) -> list[str]:
    autorizados = {u["uid"] for u in almacen.usuarios_autorizados()}
    if sol.modo == "todos":
        if not autorizados:
            raise ErrorEnvio(400, "No hay usuarios autorizados")
        if len(autorizados) > MAX_DESTINATARIOS:
            raise ErrorEnvio(400, f"Máximo {MAX_DESTINATARIOS} destinatarios por envío")
        return sorted(autorizados)
    desconocidos = [u for u in sol.destinatarios if u not in autorizados]
    if desconocidos:
        raise ErrorEnvio(400, f"Destinatario(s) no autorizado(s): {', '.join(desconocidos)}")
    return list(sol.destinatarios)


def procesar_envio(almacen: Almacen, emisor: Emisor, admin_uid: str, data: dict | None,
                   ahora: str) -> dict:
    """Crea (o reanuda) la notificación y la envía a cada destinatario pendiente."""
    sol = validar_solicitud(data)
    firma = huella(sol)

    existente = almacen.obtener_notificacion(sol.nid)
    reintento = existente is not None
    if existente is None:
        destinatarios = resolver_destinatarios(almacen, sol)
        doc = {
            "title": sol.titulo,
            "body": sol.cuerpo,
            "mode": sol.modo,
            "recipients": destinatarios,
            "createdBy": admin_uid,
            "createdAt": ahora,
            "hash": firma,
            "status": "procesando",
        }
        if not almacen.crear_notificacion(sol.nid, doc):
            # Otro intento simultáneo la creó primero: se trata como reintento.
            existente = almacen.obtener_notificacion(sol.nid)
            reintento = True
    if existente is not None:
        if existente.get("hash") != firma or existente.get("createdBy") != admin_uid:
            raise ErrorEnvio(409, "Ese ID ya se usó con otro contenido o por otro administrador")
        destinatarios = list(existente.get("recipients", []))

    datos_base = {"tipo": "aviso", "nid": sol.nid}
    entregas = []
    omitidos = 0
    for uid in destinatarios:
        previa = almacen.obtener_entrega(sol.nid, uid)
        if previa and previa.get("status") in FINALES:
            omitidos += 1
            entregas.append({"uid": uid, **previa, "omitida": True})
            continue

        # Historial del usuario antes del push (idempotente: no reescribe readAt).
        almacen.guardar_en_bandeja(uid, sol.nid, {
            "title": sol.titulo,
            "body": sol.cuerpo,
            "createdAt": ahora,
            "readAt": None,
        })

        tokens = []
        aceptados = 0
        for disp in almacen.dispositivos_de(uid):
            res = emisor.enviar(disp["token"], disp.get("platform", "android"),
                                {**datos_base, "uid": uid}, sol.nid)
            if res.ok:
                aceptados += 1
            elif res.invalido:
                almacen.borrar_dispositivo(disp["id"])
            tokens.append({
                "dispositivo": disp["id"],
                "plataforma": disp.get("platform", "android"),
                "resultado": "aceptado" if res.ok else ("token_invalido" if res.invalido else "error"),
                "messageId": res.message_id,
                "codigo": res.codigo,
            })

        if aceptados:
            estado = "aceptada"
        elif not tokens or all(t["resultado"] == "token_invalido" for t in tokens):
            estado = "sin_dispositivos"
        else:
            estado = "fallida"
        entrega = {
            "status": estado,
            "tokens": tokens,
            "intentos": int((previa or {}).get("intentos", 0)) + 1,
            "updatedAt": ahora,
        }
        almacen.guardar_entrega(sol.nid, uid, entrega)
        entregas.append({"uid": uid, **entrega, "omitida": False})

    resumen = {
        "aceptadas": sum(1 for e in entregas if e["status"] == "aceptada"),
        "sin_dispositivos": sum(1 for e in entregas if e["status"] == "sin_dispositivos"),
        "fallidas": sum(1 for e in entregas if e["status"] == "fallida"),
    }
    estado_general = "completada" if resumen["fallidas"] == 0 else "parcial"
    almacen.actualizar_notificacion(sol.nid, {"status": estado_general, "summary": resumen,
                                              "updatedAt": ahora})
    return {
        "id": sol.nid,
        "status": estado_general,
        "reintento": reintento,
        "omitidos": omitidos,
        "summary": resumen,
        "deliveries": entregas,
    }


# ---------- Dobles de prueba (también sirven para desarrollar sin FCM) ----------
class AlmacenMemoria:
    def __init__(self):
        self.notificaciones: dict[str, dict] = {}
        self.entregas: dict[tuple[str, str], dict] = {}
        self.bandejas: dict[str, dict[str, dict]] = {}
        self.dispositivos: dict[str, dict] = {}
        self.usuarios: dict[str, dict] = {}

    def obtener_notificacion(self, nid):
        doc = self.notificaciones.get(nid)
        return dict(doc) if doc else None

    def crear_notificacion(self, nid, doc):
        if nid in self.notificaciones:
            return False
        self.notificaciones[nid] = dict(doc)
        return True

    def actualizar_notificacion(self, nid, campos):
        self.notificaciones[nid].update(campos)

    def obtener_entrega(self, nid, uid):
        doc = self.entregas.get((nid, uid))
        return dict(doc) if doc else None

    def guardar_entrega(self, nid, uid, doc):
        self.entregas[(nid, uid)] = dict(doc)

    def guardar_en_bandeja(self, uid, nid, doc):
        self.bandejas.setdefault(uid, {}).setdefault(nid, dict(doc))

    def dispositivos_de(self, uid):
        return [dict(d, id=i) for i, d in self.dispositivos.items() if d["uid"] == uid]

    def borrar_dispositivo(self, dispositivo_id):
        self.dispositivos.pop(dispositivo_id, None)

    def usuarios_autorizados(self):
        return [{"uid": u, **d} for u, d in sorted(self.usuarios.items())]


class EmisorFalso:
    """Registra los envíos. `respuestas` permite forzar errores por token."""

    def __init__(self, respuestas: dict[str, ResultadoToken] | None = None):
        self.respuestas = respuestas or {}
        self.enviados: list[tuple[str, dict]] = []

    def enviar(self, token, plataforma, datos, nid):
        self.enviados.append((token, dict(datos)))
        if token in self.respuestas:
            return self.respuestas[token]
        return ResultadoToken(ok=True, message_id=f"fake/{len(self.enviados)}")
