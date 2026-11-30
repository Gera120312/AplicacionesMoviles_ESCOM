"""Tareas administrativas desde un entorno confiable (Práctica 7).

El rol administrador se asigna aquí con el Admin SDK (custom claim `admin`), nunca desde la app.
Requiere la llave de la cuenta de servicio (GOOGLE_APPLICATION_CREDENTIALS) o los emuladores.

    python manage.py set-admin correo@ejemplo.com
    python manage.py remove-admin correo@ejemplo.com

Con Docker:
    docker compose run --rm web python manage.py set-admin correo@ejemplo.com
"""

import sys

import firebase_service


def main(argv):
    if len(argv) != 3 or argv[1] not in ("set-admin", "remove-admin"):
        print(__doc__)
        return 2
    admin = argv[1] == "set-admin"
    uid = firebase_service.asignar_admin(argv[2], admin)
    if admin:
        print(f"{argv[2]} ({uid}) ahora es administrador. En la app: Perfil > Actualizar rol.")
    else:
        print(f"{argv[2]} ({uid}) ya no es administrador. Sus sesiones se revocaron.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
