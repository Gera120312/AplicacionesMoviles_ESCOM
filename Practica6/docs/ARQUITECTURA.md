# Arquitectura

## Diagrama

```mermaid
flowchart TB
  subgraph Apps["Aplicaciones Flutter (UI)"]
    J["juego_archivos<br/>Ruta de Sumas P6<br/>· control por movimiento<br/>· pantalla de sensores<br/>· duelo BLE"]
    G["gestor_archivos<br/>Gestor P6<br/>· borrado con biometría<br/>· transferencia BLE<br/>· consulta web BLE"]
  end
  subgraph Plat["paquetes/p6_plataforma (adaptadores)"]
    BLE["EnlaceBleAnfitrion / EnlaceBleCliente<br/>(bluetooth_low_energy)"]
    SEN["AcelerometroFisico / GiroscopioFisico<br/>(sensors_plus)"]
    BIO["AutenticadorSistema<br/>(local_auth)"]
    W["PantallaSensores · IndicadorEnlace"]
  end
  subgraph Core["paquetes/p6_core (Dart puro, probado sin dispositivo)"]
    P["Mensaje · Fragmentador/Reensamblador · Deduplicador"]
    E["Enlace (interfaz) · EnlaceTramas · EnlaceMemoria"]
    S["FuenteSensor · MonitorSensor · DetectorInclinacion/Giro"]
    T["SesionTransferencia · AlmacenDisco · Historial · Cola"]
    WEB["PoliticaWeb · IntermediarioWeb · ClienteWebRemoto"]
  end
  J --> Plat
  G --> Plat
  J --> Core
  G --> Core
  Plat --> Core
  BLE -. implementa .-> E
  SEN -. implementa .-> S
```

La lógica (protocolo, estados, validaciones y políticas) vive en `p6_core`,
que no depende de Flutter ni de BLE. Los adaptadores de plataforma sólo
traducen hacia los plugins. Gracias a esto, las pruebas usan `EnlaceMemoria` y
`FuenteSimulada`, que reproducen tramas pequeñas, duplicados, desconexiones y
sensores ausentes o con valores extremos.

## Estructura

```
Practica6/
├── paquetes/
│   ├── p6_core/           lógica común + 62 pruebas
│   └── p6_plataforma/     BLE, sensores, biometría, widgets compartidos
├── juego_archivos/        Ruta de Sumas (base: Práctica 4) + duelo y sensores
│   └── lib/duelo/         duelo_logica.dart, sesion_duelo.dart, persistencia
├── gestor_archivos/       Gestor (base: Práctica 4) + pestaña Bluetooth
│   └── lib/bluetooth/     transferencia y consulta web
├── docs/                  arquitectura, protocolo, consulta web, matriz, guía
└── evidencias/android/    capturas reales del emulador
```

## Tecnología y versiones

| Elemento | Versión |
|---|---|
| Flutter / Dart | 3.47.2 / 3.13.2 |
| Android | `minSdk 24`, `compileSdk`/`targetSdk 36` (valores de Flutter) |
| iOS | Deployment target 15.0 (los plugins piden 13.0 como mínimo) |
| bluetooth_low_energy (+ _android, _darwin) | 6.2.1 · central **y** periférico GATT en Android e iOS |
| sensors_plus | 7.1.1 |
| local_auth (+ _android 2.3.0, _darwin 2.0.5) | 3.0.2 |
| crypto (SHA-256) | 3.0.8 |
| shared_preferences | 2.5.6 |
| file_picker | 10.3.10 |
| path_provider | 2.1.6 |

Se eligió `bluetooth_low_energy` porque implementa los dos roles GATT con la
misma API en Android e iOS. `flutter_blue_plus` sólo ofrece el rol central.

## Decisiones

| Decisión | Motivo |
|---|---|
| BLE GATT en lugar de Bluetooth Classic | Interoperar Android ↔ iOS. RFCOMM no está disponible para apps iOS sin MFi. |
| Un servicio por función | El cliente sólo ve anfitriones de la función que busca. |
| Escritura con respuesta en RX | Confirmación ATT de cada trama y orden garantizado. |
| Fragmentación con la capacidad negociada | No existe un tamaño de paquete universal (MTU de 23 a 517). |
| Anfitrión autoritativo en el duelo | Un solo validador evita estados divergentes; el estado completo con `version` permite recuperarse de duplicados y reconexiones. |
| Tablero derivado de semilla + ronda | Sólo se transmiten jugadas y estado, no el tablero. |
| Transferencia *stop-and-wait* sin reanudación | Más simple de probar. Ninguna transferencia parcial puede quedar como completa. |
| Temporal privado y SHA-256 antes de confirmar | Se garantizan integridad y longitud. Nunca se usa una ruta recibida. |
| Código de sala en *manufacturer data* (Android) o nombre local (iOS) | En Android, `name` renombraría el adaptador del teléfono; iOS sólo anuncia nombre y UUIDs. |
| Sensores a 10 Hz con cancelación en pausa | Suficiente para interacción y ahorra batería. |
| `biometricOnly: false` | La alternativa del sistema (PIN o patrón) es válida. Si el equipo no tiene bloqueo, la app pide escribir el nombre exacto. |

## Sensores (Ejercicio 1)

* **Acelerómetro** (m/s², incluye gravedad): inclinar el teléfono más de
  3 m/s² en un eje (≈18°) mueve el cursor naranja del tablero. Hay un
  intervalo mínimo de 350 ms entre movimientos.
* **Giroscopio** (rad/s): un giro de muñeca sobre Z mayor a 3 rad/s
  selecciona la casilla bajo el cursor. Tiene 700 ms de enfriamiento.
* Se usan en la partida individual y en el duelo (botón de rotación en la barra
  superior).
* La pantalla *Sensores* muestra valor x/y/z, magnitud, unidad, instante,
  estado (recibiendo, sin datos, ausente, pausado, lectura inválida) y origen
  **FÍSICO** o **SIMULADO**.
* Ausencia de datos: si en 2 s no llega ninguna lectura, el estado pasa a
  *Sin datos recientes*. El sensor ausente se detecta por el error `NO_SENSOR`.
  Los valores no finitos se descartan y se cuentan.
* Ciclo de vida: con `paused`/`hidden` se cancelan las suscripciones y con
  `resumed` se restablecen. Pausar la partida también detiene los sensores.
  Todo queda en la bitácora visible.
* La biometría **no** cuenta como sensor de movimiento.

## Biometría (gestor)

Al **eliminar** un archivo o carpeta se pide primero la confirmación habitual
y después `local_auth`:

| Resultado | Comportamiento |
|---|---|
| Autorizado (huella, rostro o PIN/patrón del sistema) | Se elimina. |
| Cancelado o tiempo agotado | No se elimina; aviso. |
| Bloqueo por intentos | No se elimina; aviso. |
| Sin bloqueo configurado | Alternativa: escribir el nombre exacto (confirma la intención, no la identidad). |
| Error del sistema | No se elimina; se muestra el código. |

La app nunca recibe la huella ni el rostro: el sistema sólo responde sí o no.
La biometría tampoco cifra archivos.

## Permisos y ciclo de vida

### Android (`AndroidManifest.xml`)

| Permiso | Versión | Uso |
|---|---|---|
| `BLUETOOTH_SCAN` (`neverForLocation`) | 12+ | Rol cliente: buscar anfitriones. No se deriva ubicación. |
| `BLUETOOTH_CONNECT` | 12+ | Conectar y operar GATT en ambos roles. |
| `BLUETOOTH_ADVERTISE` | 12+ | Rol anfitrión: anunciar el servicio. |
| `BLUETOOTH`, `BLUETOOTH_ADMIN` | ≤ 11 (`maxSdkVersion 30`) | Permisos clásicos requeridos por BLE. |
| `ACCESS_FINE/COARSE_LOCATION` | ≤ 11 (`maxSdkVersion 30`) | El sistema exige ubicación para buscar BLE antes de Android 12. En 12+ **no** se solicita. |
| `INTERNET` | todas (sólo gestor) | Rol intermediario A. |
| `USE_BIOMETRIC` | todas (sólo gestor) | BiometricPrompt. |

* Los permisos se piden **al usar** la función (crear o buscar sala), no al
  abrir la app. El plugin pide BUSCAR+CONECTAR para el rol central y
  ANUNCIAR+CONECTAR para el periférico.
* Rechazo o revocación: la pantalla muestra *Permiso de Bluetooth denegado*
  con **Reintentar** y **Abrir ajustes**. Bluetooth apagado y BLE no
  disponible tienen mensajes propios. La app nunca se cierra.
* `uses-feature` de BLE, acelerómetro y giroscopio con `required=false`: la app
  se instala en equipos sin esos componentes y lo informa.

### iOS (`Info.plist`)

* `NSBluetoothAlwaysUsageDescription`: motivo del uso de Bluetooth.
* `NSMotionUsageDescription`: motivo de leer acelerómetro y giroscopio.
* `NSFaceIDUsageDescription` (gestor).
* CoreBluetooth no permite desconectar a una central desde el periférico. Por
  eso, en iOS la opción *Forzar desconexión* del anfitrión no corta el enlace;
  el invitado sí puede desconectarse.

### Primer plano

Todas las funciones trabajan en primer plano. Los avisos (aceptar archivo,
solicitud de unión, errores) son diálogos y avisos locales dentro de la app.
