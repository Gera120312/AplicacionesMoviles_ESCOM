"""Segundo cliente para pruebas y para reproducir mensajes (Práctica 7).

Hace lo mismo que la app, pero desde la terminal, para cuando sólo hay un teléfono:
- Inicia sesión o se registra con Firebase Authentication (API REST pública, con la API key del
  proyecto; no usa la llave de servicio).
- Crea el perfil en Firestore pasando por las mismas reglas que la app.
- Llama al backend con el ID token, igual que el panel de administración.

    set FIREBASE_API_KEY=<api_key de google-services.json>
    python cliente_prueba.py registrar   --correo beto@x.test --clave Secreto123 --nombre "Beto"
    python cliente_prueba.py destinatarios --correo jefa@x.test --clave Secreto123
    python cliente_prueba.py enviar --correo jefa@x.test --clave Secreto123 \
        --modo uno --para <uid> --titulo "Junta" --cuerpo "Mañana a las 10" [--id av-...]
    python cliente_prueba.py api --correo ana@x.test --clave Secreto123 GET /admin/recipients

API_BASE_URL (por defecto http://localhost:5000) indica el backend.
"""

import argparse
import json
import os
import secrets
import sys
import urllib.error
import urllib.request

IDENTITY = "https://identitytoolkit.googleapis.com/v1/accounts:{}?key={}"


def _http(method, url, body=None, token=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw or b"{}")
        except ValueError:
            return e.code, {"raw": raw.decode("utf-8", "replace")}


def sesion(api_key, correo, clave, registrar=False):
    status, data = _http("POST", IDENTITY.format("signUp" if registrar else "signInWithPassword", api_key),
                         {"email": correo, "password": clave, "returnSecureToken": True})
    if status != 200:
        sys.exit(f"Firebase Auth respondió {status}: {data.get('error', {}).get('message', data)}")
    return data["localId"], data["idToken"], data.get("projectId")


def crear_perfil(proyecto, uid, token, nombre):
    """Commit con transformaciones REQUEST_TIME: las reglas exigen createdAt/updatedAt = request.time."""
    base = f"projects/{proyecto}/databases/(default)/documents"
    body = {"writes": [{
        "update": {"name": f"{base}/users/{uid}", "fields": {
            "displayName": {"stringValue": nombre}, "career": {"stringValue": ""}, "bio": {"stringValue": ""}}},
        "updateTransforms": [
            {"fieldPath": "createdAt", "setToServerValue": "REQUEST_TIME"},
            {"fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"}],
        "currentDocument": {"exists": False},
    }]}
    return _http("POST", f"https://firestore.googleapis.com/v1/{base}:commit", body, token)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("accion", choices=["registrar", "destinatarios", "enviar", "api", "uid"])
    p.add_argument("resto", nargs="*", help="Para 'api': MÉTODO RUTA [JSON]")
    p.add_argument("--correo", required=True)
    p.add_argument("--clave", required=True)
    p.add_argument("--nombre")
    p.add_argument("--proyecto", default=os.environ.get("FIREBASE_PROJECT_ID"))
    p.add_argument("--modo", choices=["uno", "varios", "todos"])
    p.add_argument("--para", nargs="*", default=[])
    p.add_argument("--titulo")
    p.add_argument("--cuerpo")
    p.add_argument("--id", help="ID estable del aviso (repetirlo = reintento)")
    a = p.parse_args()

    api_key = os.environ.get("FIREBASE_API_KEY")
    if not api_key:
        sys.exit("Define FIREBASE_API_KEY (campo api_key.current_key de google-services.json).")
    backend = os.environ.get("API_BASE_URL", "http://localhost:5000")

    if a.accion == "registrar":
        uid, token, _ = sesion(api_key, a.correo, a.clave, registrar=True)
        if not a.proyecto:
            sys.exit("Define FIREBASE_PROJECT_ID o --proyecto para crear el perfil.")
        status, data = crear_perfil(a.proyecto, uid, token, a.nombre or a.correo.split("@")[0])
        print(json.dumps({"uid": uid, "perfil": status}, ensure_ascii=False))
        return
    uid, token, _ = sesion(api_key, a.correo, a.clave)
    if a.accion == "uid":
        print(uid)
        return
    if a.accion == "destinatarios":
        status, data = _http("GET", f"{backend}/admin/recipients", token=token)
    elif a.accion == "enviar":
        cuerpo = {"id": a.id or f"av-{secrets.token_hex(10)}", "title": a.titulo, "body": a.cuerpo,
                  "mode": a.modo, "recipients": a.para}
        status, data = _http("POST", f"{backend}/admin/notifications", cuerpo, token)
    else:
        metodo, ruta = a.resto[0], a.resto[1]
        body = json.loads(a.resto[2]) if len(a.resto) > 2 else None
        status, data = _http(metodo, f"{backend}{ruta}", body, token)
    print(status)
    print(json.dumps(data, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
