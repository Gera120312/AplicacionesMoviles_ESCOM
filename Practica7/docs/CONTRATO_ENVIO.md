# Contrato de la API (Práctica 7)

Base: `http://localhost:5000` en desarrollo, o la URL HTTPS del túnel (`docker compose --profile https up`).

Todas las rutas, salvo `/`, requieren `Authorization: Bearer <ID token de Firebase>`. El backend
lo verifica con el Admin SDK (`verify_id_token(check_revoked=True)`):

| Caso | Respuesta |
|---|---|
| Falta el token | `401 {"message": "Falta el token de sesión"}` |
| Token inválido, expirado o revocado; cuenta deshabilitada | `401` |
| No se pudo contactar a Firebase | `503` |
| Ruta `/admin/*` sin `admin == true` en el token | `403 {"message": "Acceso denegado: se requiere rol administrador"}` |

## Envío de notificaciones

### `POST /admin/notifications`

Sólo administradores. Crea la notificación con un ID estable, la guarda en el historial y en la
bandeja de cada destinatario, y después envía el push.

```json
{
  "id": "av-k3m9x0q2w8e7r6t5y4u1",
  "title": "Junta de equipo",
  "body": "Mañana a las 10 en el salón 2",
  "mode": "varios",
  "recipients": ["uidAna", "uidBeto"]
}
```

| Campo | Regla |
|---|---|
| `id` | 8 a 64 caracteres `[A-Za-z0-9_-]`. Lo genera la app y lo conserva para los reintentos. |
| `title` | 1 a 80 caracteres |
| `body` | 1 a 500 caracteres |
| `mode` | `uno` (exactamente 1 UID), `varios` (2 a 500 UID únicos), `todos` (sin lista: se resuelve con todos los usuarios con perfil) |
| `recipients` | UID de usuarios autorizados (con perfil en `users/`) |

**Respuesta** `201` (primer envío) o `200` (reintento con el mismo ID y contenido):

```json
{
  "id": "av-k3m9x0q2w8e7r6t5y4u1",
  "status": "completada",
  "reintento": false,
  "omitidos": 0,
  "summary": {"aceptadas": 1, "sin_dispositivos": 1, "fallidas": 0},
  "deliveries": [
    {
      "uid": "uidAna",
      "status": "aceptada",
      "intentos": 1,
      "omitida": false,
      "updatedAt": "2026-11-29T20:56:00+00:00",
      "tokens": [
        {"dispositivo": "3f2a…", "plataforma": "android", "resultado": "aceptado",
         "messageId": "projects/…/messages/0:17…", "codigo": null}
      ]
    },
    {"uid": "uidBeto", "status": "sin_dispositivos", "tokens": [], "intentos": 1, "omitida": false}
  ]
}
```

| `deliveries[].status` | Significado |
|---|---|
| `aceptada` | FCM aceptó el mensaje para al menos un dispositivo. **No** significa que el usuario lo vio: la lectura es `readAt` en su bandeja. |
| `sin_dispositivos` | No hay tokens válidos. El aviso queda en su bandeja. |
| `fallida` | Todos los envíos fallaron por un error recuperable (p. ej. `UNAVAILABLE`). Se puede reintentar. |

`tokens[].resultado`: `aceptado`, `token_invalido` (el dispositivo se borra) o `error`.
`status` general: `completada` si no hay fallidas; `parcial` si alguna falló.

**Idempotencia**

* El mismo `id` con el mismo contenido y el mismo administrador es un reintento. Se omiten los
  destinatarios con estado `aceptada` o `sin_dispositivos` (`omitidos`) y se reenvía sólo a los
  `fallida`, incrementando `intentos`.
* El mismo `id` con otro contenido, o usado por otro administrador: `409`.
* La bandeja se crea con `create()`: un reintento no sobrescribe el aviso ni borra `readAt`.

**Errores**: `400` validación (mensaje en español), `403` sin rol, `409` ID reutilizado.

**Mensaje FCM** que se envía a cada token:

```json
{
  "token": "<token de registro>",
  "notification": {"title": "Inventario P7", "body": "Tienes un aviso nuevo. Ábrelo en la app para leerlo."},
  "data": {"tipo": "aviso", "nid": "<id>", "uid": "<uid del destinatario>"},
  "android": {"priority": "high", "collapse_key": "<id>", "notification": {"tag": "<id>", "channel_id": "avisos"}},
  "apns": {"headers": {"apns-collapse-id": "<id>", "apns-priority": "10"}, "payload": {"aps": {"sound": "default"}}}
}
```

### `GET /admin/notifications/<id>`

Sólo administradores. Devuelve la notificación (sin la huella interna) y el estado por
destinatario (`pendiente` si aún no se procesó). `404` si no existe.

### `GET /admin/recipients`

Sólo administradores. Únicamente lo necesario para elegir destinatarios:

```json
{"recipients": [{"uid": "uidAna", "displayName": "Ana", "devices": 1}]}
```

## Dispositivos

| Método y ruta | Cuerpo | Efecto |
|---|---|---|
| `POST /devices` | `{"token": "<20 a 4096 car.>", "platform": "android" \| "ios"}` | Asocia el token al UID del ID token. Si pertenecía a otra cuenta, se reasigna. Conserva los 10 más recientes. |
| `DELETE /devices` | `{"token": "…"}` | Lo elimina sólo si pertenece al usuario. |
| `GET /devices` | — | `{"devices": [{"id", "platform", "updatedAt"}]}` (sin el token). |

## Otras rutas

| Ruta | Origen | Descripción |
|---|---|---|
| `GET /me` | Nuevo | `{"uid", "username", "is_admin"}` desde el token verificado |
| `GET/POST /products`, `PUT/DELETE /products/<id>` | Práctica 5 | Inventario propio; `Idempotency-Key` en `POST` |
| `GET/POST/DELETE /history` | Práctica 5 | Historial de búsquedas |
| `GET/POST/DELETE /favorites` | Práctica 5 | Favoritos |
| `GET /admin/users`, `/admin/users/<id>/history`, `/admin/users/<id>/favorites` | Práctica 5 | Sólo administradores (claim) |

Las rutas `/register`, `/login` y `/auth/google` de la Práctica 5 se eliminaron: Firebase
Authentication las reemplaza.
