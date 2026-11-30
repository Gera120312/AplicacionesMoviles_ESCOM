# Guía de configuración y reproducción de mensajes

## 1. Configurar Firebase (plan Spark, sin costo)

1. En [console.firebase.google.com](https://console.firebase.google.com) crea un proyecto (sin
   Google Analytics).
2. **Authentication → Comenzar → Correo electrónico/contraseña → Habilitar**.
3. **Firestore Database → Crear base de datos → Edición Standard → `nam5` → Modo de producción**.
4. **Firestore → Reglas**: pega el contenido de [`firebase/firestore.rules`](../firebase/firestore.rules)
   y pulsa **Publicar**. Con la CLI y una cuenta con permisos de despliegue puedes usar
   `npm run deploy:reglas --prefix firebase` en su lugar.
5. **Configuración del proyecto → Tus apps → Android**: paquete `mx.ipn.escom.p7.inventario`.
   Descarga `google-services.json` en `app/android/app/`. Hay una plantilla sin datos en
   `google-services.json.example`.
6. **Configuración del proyecto → Cuentas de servicio → Generar nueva clave privada**: guárdala
   como `backend/secrets/service-account.json`.

`google-services.json`, `secrets/`, `.env` y `.firebaserc` están en `.gitignore`. La llave de
servicio nunca va en la app ni en el repositorio.

## 2. Levantar el backend

```powershell
cd Practica7\backend
copy .env.example .env      # FIREBASE_PROJECT_ID=<tu proyecto>, FCM_MODE=real
docker compose up --build   # http://localhost:5000
```

Sin Docker (así se hicieron las pruebas de la matriz):

```powershell
pip install -r requirements.txt
$env:GOOGLE_APPLICATION_CREDENTIALS = "$PWD\secrets\service-account.json"
$env:FIREBASE_PROJECT_ID = "<tu proyecto>"
python app.py
```

Para exponerlo por HTTPS: `docker compose --profile https up --build`. La URL de
`trycloudflare.com` aparece en `docker compose logs tunnel`.

## 3. Ejecutar la app

```powershell
cd Practica7\app
flutter pub get
flutter run                                               # emulador Android → http://10.0.2.2:5000
flutter run --dart-define=API_BASE_URL=https://xxxx.trycloudflare.com   # teléfono físico
```

El emulador necesita una imagen con **Google Play** para recibir mensajes de FCM.

## 4. Cuentas de prueba y rol de administrador

```powershell
cd Practica7\backend
$env:FIREBASE_API_KEY = "<api_key.current_key de google-services.json>"
$env:FIREBASE_PROJECT_ID = "<tu proyecto>"
python cliente_prueba.py registrar --correo beto@x.test --clave Secreto123 --nombre "Beto"
python cliente_prueba.py registrar --correo jefa@x.test --clave Secreto123 --nombre "Jefa Admin"
python manage.py set-admin jefa@x.test          # entorno confiable: Admin SDK
```

En la app, la cuenta promovida pulsa **Perfil → Actualizar rol** para obtener un token con el
claim. `python manage.py remove-admin <correo>` quita el rol y revoca sus sesiones.

## 5. Reproducir los mensajes

Para obtener el UID de una cuenta: `python cliente_prueba.py uid --correo ana@x.test --clave …`.
También aparece en **Perfil** dentro de la app.

| Caso | Pasos |
|---|---|
| Primer plano | Ana con la app abierta. `python cliente_prueba.py enviar --correo jefa@x.test --clave … --modo uno --para <uidAna> --titulo "Junta" --cuerpo "Mañana a las 10" --id av-junta-0001` → aviso en la app. |
| Duplicado | Repite el mismo comando: `200`, `"reintento": true`, `"omitidos": 1`, sin push nuevo. Con otro `--cuerpo` y el mismo `--id`: `409`. |
| Segundo plano | Botón Inicio y envía con otro `--id`: llega la notificación genérica. Al tocarla se abre el detalle. |
| App detenida | `adb shell am kill mx.ipn.escom.p7.inventario` y envía: la notificación llega y al tocarla la app arranca en el detalle. |
| Detención forzada | `adb shell am force-stop mx.ipn.escom.p7.inventario` y envía: FCM responde `aceptado`, pero `adb logcat \| findstr c2dm` muestra `result=CANCELLED` y no aparece nada. El aviso está en la bandeja al abrir la app. |
| Sin red / reconexión | `adb shell svc wifi disable` y `adb shell svc data disable`: la bandeja se lee desde la caché. Envía y vuelve a activar la red: llega el aviso diferido y se sube lo marcado como leído. |
| Permiso denegado | **Perfil → Activar notificaciones → No permitir**. El historial sigue disponible; **Abrir ajustes** permite activarlo. |
| Renovación de token | **Perfil → Renovar token**: cambia el id del dispositivo. |
| Token inválido | `python cliente_prueba.py api POST /devices '{"token":"token-viejo-123456789012345","platform":"android"}' --correo beto@x.test --clave …` y envía a Beto: `token_invalido` y el dispositivo se borra. |
| Cambio de cuenta | Ana recibe un aviso en segundo plano sin abrirlo. Cierra sesión y entra Beto. Al tocar la notificación de Ana aparece “El aviso es para otra cuenta”. Un envío a Ana queda `sin_dispositivos`. |
| Panel | Inicia sesión con la administradora → ícono de administración → **Enviar** (uno, varios o todos) → **Reintentar envío** → **Historial**. |
| Sesión revocada | `python manage.py remove-admin jefa@x.test` y pulsa sincronizar en la app: `401` y regreso al ingreso con el aviso. |

## 6. Comportamiento del sistema y limitaciones

* **Entrega diferida**: FCM guarda el mensaje si el teléfono está sin red y lo entrega al
  reconectar. No hay garantía de tiempo de entrega.
* **Aceptado no es entregado**: FCM puede aceptar un mensaje que Android nunca muestra. Pasa
  con una app detenida a la fuerza (el sistema descarta el broadcast hasta que el usuario la
  abre) o con un token reemplazado. Por eso el historial vive en Firestore y la app lo muestra
  aunque el push no llegue.
* **Primer plano en Android**: el sistema no muestra la notificación; la app muestra su propio aviso.
* **Notificaciones visibles de otra cuenta**: si la bandeja del sistema conserva una
  notificación de la cuenta anterior, sólo muestra el texto genérico. Al tocarla no se navega
  porque el UID no coincide.
* **iOS**: requiere una Mac con Xcode, una cuenta de Apple Developer con la capacidad *Push
  Notifications* y una llave APNs (`.p8`) cargada en **Firebase → Configuración del proyecto →
  Cloud Messaging**. Después hay que agregar `GoogleService-Info.plist` a `Runner` en Xcode y
  probar en un iPhone físico, porque el simulador no siempre entrega el token APNs. En esta
  entrega no se tuvo acceso a una Mac.

## 7. Desarrollo sin proyecto real (emuladores)

```powershell
cd Practica7\firebase
npm install
npm run emuladores                  # Auth :9099, Firestore :8085, UI :4000
```

```powershell
cd Practica7\backend
$env:FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099"; $env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8085"
$env:GCLOUD_PROJECT = "demo-p7"; $env:FCM_MODE = "fake"
python app.py
```

```powershell
cd Practica7\app
flutter run --dart-define=USE_EMULATORS=true
```

FCM no tiene emulador. En este modo el push aparece como “no disponible” y el backend usa el
emisor de prueba; el resto (autenticación, reglas, perfil, bandeja y panel) funciona igual.
