"""Adaptadores de Firebase Admin SDK (Práctica 7, nuevo).

- Verificación del ID token de Firebase Authentication (firma, expiración, proyecto y revocación).
- Almacén Firestore para notificaciones, bandejas y dispositivos.
- Emisor FCM (HTTP v1 a través del Admin SDK).

Las credenciales nunca están en el repositorio. Se toman de:
- `GOOGLE_APPLICATION_CREDENTIALS`: ruta a la llave de la cuenta de servicio (montada en Docker
  desde `secrets/`, que está en .gitignore), o
- los emuladores de Firebase (`FIREBASE_AUTH_EMULATOR_HOST`, `FIRESTORE_EMULATOR_HOST`), que no
  requieren credenciales.
"""

from __future__ import annotations

import hashlib
import logging
import os

import firebase_admin
from firebase_admin import auth, credentials, exceptions, firestore, messaging

from notifications import ResultadoToken

log = logging.getLogger(__name__)

MAX_DISPOSITIVOS_POR_CUENTA = 10
_app = None


def usa_emuladores() -> bool:
    return bool(os.environ.get("FIREBASE_AUTH_EMULATOR_HOST") or os.environ.get("FIRESTORE_EMULATOR_HOST"))


def iniciar():
    global _app
    if _app is not None:
        return _app
    proyecto = os.environ.get("GCLOUD_PROJECT") or os.environ.get("FIREBASE_PROJECT_ID")
    opciones = {"projectId": proyecto} if proyecto else None
    if usa_emuladores():
        # Los emuladores aceptan cualquier credencial; no se usa ninguna llave real.
        _app = firebase_admin.initialize_app(options=opciones)
    else:
        ruta = os.environ.get("GOOGLE_APPLICATION_CREDENTIALS")
        cred = credentials.Certificate(ruta) if ruta else credentials.ApplicationDefault()
        _app = firebase_admin.initialize_app(cred, opciones)
    return _app


def verificar_token(raw: str) -> dict:
    """Devuelve los claims del ID token o lanza ValueError."""
    iniciar()
    try:
        return auth.verify_id_token(raw, check_revoked=True)
    except auth.RevokedIdTokenError as e:
        raise ValueError("Sesión revocada") from e
    except auth.UserDisabledError as e:
        raise ValueError("Cuenta deshabilitada") from e
    except (auth.InvalidIdTokenError, auth.ExpiredIdTokenError, auth.CertificateFetchError) as e:
        raise ValueError("Token de Firebase inválido o expirado") from e


def asignar_admin(email: str, admin: bool) -> str:
    """Asigna o quita el claim `admin`. Sólo se ejecuta desde manage.py (entorno confiable)."""
    iniciar()
    usuario = auth.get_user_by_email(email)
    claims = dict(usuario.custom_claims or {})
    if admin:
        claims["admin"] = True
    else:
        claims.pop("admin", None)
    auth.set_custom_user_claims(usuario.uid, claims or None)
    if not admin:
        # Al quitar el rol se revocan las sesiones: el token viejo con admin=true deja de valer.
        auth.revoke_refresh_tokens(usuario.uid)
    return usuario.uid


def id_dispositivo(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()[:40]


class AlmacenFirestore:
    def __init__(self):
        app = iniciar()
        if os.environ.get("FIRESTORE_EMULATOR_HOST"):
            # El emulador no valida credenciales; se evita buscar credenciales por defecto.
            from google.auth.credentials import AnonymousCredentials
            from google.cloud import firestore as gcf
            self.db = gcf.Client(project=app.project_id, credentials=AnonymousCredentials())
        else:
            self.db = firestore.client()

    # --- notificaciones ---
    def obtener_notificacion(self, nid):
        snap = self.db.collection("notifications").document(nid).get()
        return snap.to_dict() if snap.exists else None

    def crear_notificacion(self, nid, doc):
        from google.api_core.exceptions import AlreadyExists, Conflict
        try:
            self.db.collection("notifications").document(nid).create(doc)
            return True
        except (AlreadyExists, Conflict):
            return False

    def actualizar_notificacion(self, nid, campos):
        self.db.collection("notifications").document(nid).update(campos)

    def obtener_entrega(self, nid, uid):
        snap = self.db.collection("notifications").document(nid).collection("deliveries").document(uid).get()
        return snap.to_dict() if snap.exists else None

    def guardar_entrega(self, nid, uid, doc):
        self.db.collection("notifications").document(nid).collection("deliveries").document(uid).set(doc)

    def guardar_en_bandeja(self, uid, nid, doc):
        from google.api_core.exceptions import AlreadyExists, Conflict
        try:
            self.db.collection("users").document(uid).collection("inbox").document(nid).create(doc)
        except (AlreadyExists, Conflict):
            pass  # Reintento: se conserva el original (y su readAt).

    # --- dispositivos ---
    def dispositivos_de(self, uid):
        docs = self.db.collection("devices").where(filter=firestore.FieldFilter("uid", "==", uid)).stream()
        return [dict(d.to_dict(), id=d.id) for d in docs]

    def borrar_dispositivo(self, dispositivo_id):
        self.db.collection("devices").document(dispositivo_id).delete()

    def registrar_dispositivo(self, uid, token, plataforma, ahora):
        """Asocia el token a la cuenta. Si el token pertenecía a otra cuenta (cambio de cuenta en
        el mismo teléfono) se reasigna, así la cuenta anterior deja de recibir en ese equipo."""
        did = id_dispositivo(token)
        self.db.collection("devices").document(did).set({
            "uid": uid, "token": token, "platform": plataforma, "updatedAt": ahora,
        })
        propios = sorted(self.dispositivos_de(uid), key=lambda d: d.get("updatedAt", ""), reverse=True)
        for viejo in propios[MAX_DISPOSITIVOS_POR_CUENTA:]:
            self.borrar_dispositivo(viejo["id"])
        return did

    def quitar_dispositivo(self, uid, token):
        did = id_dispositivo(token)
        ref = self.db.collection("devices").document(did)
        snap = ref.get()
        if snap.exists and snap.to_dict().get("uid") == uid:
            ref.delete()
            return True
        return False

    # --- usuarios ---
    def usuarios_autorizados(self):
        """Usuarios del entorno de práctica: tienen perfil en Firestore."""
        return [{"uid": d.id, "displayName": (d.to_dict() or {}).get("displayName", "")}
                for d in self.db.collection("users").stream()]

    def resumen_destinatarios(self):
        conteo = {}
        for d in self.db.collection("devices").stream():
            uid = (d.to_dict() or {}).get("uid")
            conteo[uid] = conteo.get(uid, 0) + 1
        return [{"uid": u["uid"], "displayName": u["displayName"], "devices": conteo.get(u["uid"], 0)}
                for u in self.usuarios_autorizados()]


class EmisorFcm:
    """Envía un mensaje por token con el Admin SDK (API HTTP v1 de FCM)."""

    def __init__(self):
        iniciar()

    def enviar(self, token, plataforma, datos, nid):
        mensaje = messaging.Message(
            token=token,
            data=datos,
            # Carga visible genérica: sin datos personales ni el contenido del aviso.
            notification=messaging.Notification(
                title="Inventario P7",
                body="Tienes un aviso nuevo. Ábrelo en la app para leerlo.",
            ),
            android=messaging.AndroidConfig(
                priority="high",
                collapse_key=nid,
                # La misma etiqueta reemplaza la notificación anterior: un reenvío no se duplica.
                notification=messaging.AndroidNotification(tag=nid, channel_id="avisos"),
            ),
            apns=messaging.APNSConfig(
                headers={"apns-collapse-id": nid[:64], "apns-priority": "10"},
                payload=messaging.APNSPayload(aps=messaging.Aps(sound="default")),
            ),
        )
        try:
            return ResultadoToken(ok=True, message_id=messaging.send(mensaje))
        except (messaging.UnregisteredError, messaging.SenderIdMismatchError) as e:
            return ResultadoToken(ok=False, codigo=e.code, invalido=True)
        except exceptions.InvalidArgumentError as e:
            return ResultadoToken(ok=False, codigo="INVALID_ARGUMENT", invalido=True)
        except exceptions.FirebaseError as e:
            log.warning("FCM rechazó el envío: %s", e.code)
            return ResultadoToken(ok=False, codigo=str(e.code))
