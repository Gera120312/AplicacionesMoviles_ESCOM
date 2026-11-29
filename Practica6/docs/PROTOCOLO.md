# Contrato del protocolo BLE (versión 1)

Este documento es la referencia de interoperabilidad entre Android e iOS. La
implementación está en `paquetes/p6_core` (lógica, Dart puro) y
`paquetes/p6_plataforma/lib/src/ble/enlace_ble.dart` (transporte).

## 1. Servicios y características GATT

Cada función usa su propio servicio, de modo que un cliente sólo encuentra
anfitriones de la función que busca.

| Función | UUID del servicio |
|---|---|
| Duelo (juego) | `6c1d4500-0001-4e50-9a36-0000000000a1` |
| Transferencia de archivos | `6c1d4500-0002-4e50-9a36-0000000000a1` |
| Consulta web | `6c1d4500-0003-4e50-9a36-0000000000a1` |

Todos los servicios exponen las mismas dos características:

| Característica | UUID | Propiedad | Dirección |
|---|---|---|---|
| RX | `6c1d4500-1001-4e50-9a36-0000000000a1` | Write (con respuesta) | central → periférico |
| TX | `6c1d4500-1002-4e50-9a36-0000000000a1` | Notify | periférico → central |

### Roles

| Rol de la app | Rol GATT | Qué hace |
|---|---|---|
| Anfitrión | Periférico (servidor GATT) | Publica el servicio, anuncia y acepta **una** central. |
| Cliente / invitado | Central | Busca por UUID de servicio, se conecta, se suscribe a TX y escribe en RX. |

### Anuncio y código de sala

El anfitrión genera un código de 4 caracteres (sin 0/O/1/I) que se muestra en
pantalla:

* **iOS**: CoreBluetooth sólo anuncia nombre local y UUIDs; el código viaja
  como nombre local `P6-XXXX`.
* **Android**: pasar `name` al plugin renombraría el adaptador Bluetooth del
  teléfono, así que el código viaja como *manufacturer specific data* con el
  identificador `0xFFFF` (reservado por Bluetooth SIG para pruebas), 4 bytes
  ASCII.

El cliente acepta cualquiera de las dos formas.

## 2. Tramas (fragmentación)

Los mensajes se fragmentan según la capacidad **negociada** del enlace; no
existe un tamaño de paquete universal:

* Central: `getMaximumWriteLength(withResponse)` tras pedir MTU 517 en
  Android (iOS negocia el MTU automáticamente).
* Periférico: `getMaximumNotifyLength(central)`; se recalcula si cambia el MTU.
* Mínimo absoluto: 20 bytes (MTU ATT 23 − 3).

```
byte 0      0x50  ('P')   marca
bytes 1-2   uint16 BE     id del mensaje (circular)
bytes 3-4   uint16 BE     índice de la trama
bytes 5-6   uint16 BE     total de tramas
bytes 7..   fragmento del mensaje codificado
```

El reensamblador descarta tramas sin marca, índices fuera de rango, tramas
duplicadas, mensajes que superan 128 KiB y mensajes incompletos con más de 20 s.
Al desconectarse se vacía. Los envíos se serializan en una cola para que las
tramas de dos mensajes no se mezclen. Cada trama tiene 10 s para ser confirmada
por el transporte; si la escritura no regresa (enlace caído), el envío falla y
la cola continúa.

## 3. Sobre de aplicación

Cada mensaje reensamblado es JSON UTF-8:

```json
{"v":1,"c":"juego","t":"MOVE","s":"9f2c41d0a7b3e655","n":4,"b":{"ruta":[1,2,6]}}
```

| Campo | Significado |
|---|---|
| `v` | Versión del protocolo. Si no es `1` se rechaza (`VERSION`). |
| `c` | Canal: `juego`, `archivo`, `web`, `ctl`. |
| `t` | Tipo de mensaje dentro del canal. |
| `s` | Identificador de sesión: partida, transferencia o petición. |
| `n` | Número de secuencia del emisor (entero ≥ 0). |
| `b` | Cuerpo del tipo. |

Un mensaje inválido no cierra la app: se reporta en `erroresProtocolo` y se ignora.

## 4. Canal `juego` (duelo)

El **anfitrión es la autoridad**: valida turno y movimiento y difunde el
estado completo con un número `version` creciente.

| Tipo | Sentido | Cuerpo | Notas |
|---|---|---|---|
| `JOIN` | invitado → anfitrión | `nombre`, `idPartida?` | Sin `idPartida` = partida nueva; con él = reanudar. |
| `ACCEPT` | anf → inv | `estado` | Tras la aceptación explícita del usuario anfitrión. |
| `REJECT` | anf → inv | `motivo` | Rechazo del usuario u ocupado. |
| `MOVE` | inv → anf | `ruta`, `ronda`, `version` | `n` = secuencia de jugadas del invitado. |
| `STATE` | anf → inv | `estado` | Estado autoritativo. |
| `ERROR` | anf → inv | `codigo`, `mensaje`, `secuencia` | `TURNO`, `FORMA`, `TERMINADA`, `PARTIDA`. |
| `LEAVE` | ambos | `motivo` | Salida voluntaria; la partida queda `abandonada`. |
| `ENDED` | anf → inv | `motivo` | Respuesta a un `JOIN` de reanudación cuya partida ya no existe. |

Reglas:

* **Duplicados**: el anfitrión guarda `ultimaSecuenciaInvitado`; un `MOVE` con
  `n` menor o igual se ignora y sólo se reenvía el `STATE` vigente. El invitado
  ignora `STATE` con `version` menor o igual a la suya.
* **Retransmisión**: si el invitado no recibe confirmación en 4 s, reenvía el
  mismo `MOVE` (misma `n`) hasta 2 veces.
* **Tablero**: se deriva de `semilla` y `ronda`; no se transmite.
* **Persistencia**: ambos guardan `{rol, estado, sec}` en `SharedPreferences`
  después de cada cambio. Al reabrir la app, el lobby ofrece *Reanudar* o
  *Descartar*.
* **Desconexión**: el anfitrión sigue anunciando; el invitado reintenta 3
  veces (2, 4 y 6 s) y luego ofrece *Reintentar conexión*. Al reconectarse
  envía `JOIN` con `idPartida` y recibe el `STATE`.

```mermaid
sequenceDiagram
  participant I as Invitado (central)
  participant A as Anfitrión (periférico)
  I->>A: JOIN {nombre}
  Note over A: diálogo Aceptar/Rechazar
  A-->>I: ACCEPT {estado v1}
  Note over A: jugada local
  A-->>I: STATE {v2, turno=invitado}
  I->>A: MOVE n=1 {ruta}
  A-->>I: STATE {v3}
  I->>A: MOVE n=1 (duplicado)
  A-->>I: STATE {v3} (sin reaplicar)
```

## 5. Canal `archivo` (transferencia)

`s` = identificador aleatorio de 64 bits de la transferencia.

| Tipo | Sentido | Cuerpo |
|---|---|---|
| `OFFER` | emisor → receptor | `id, nombre, tipo, mime, longitud, sha256, tamBloque, bloques` |
| `ACCEPT` / `REJECT` | receptor → emisor | `codigo`, `motivo` en el rechazo |
| `BLOCK` | emisor → receptor | `i`, `d` (Base64 de hasta 4 KiB) |
| `ACK` | receptor → emisor | `i` |
| `DONE` | emisor → receptor | — |
| `COMPLETE` / `FAILED` | receptor → emisor | `codigo`, `motivo` en el fallo |
| `CANCEL` | ambos | `motivo` |

* Formatos: `txt`, `json`, `xml`, `jpg` (`jpeg` se normaliza a `jpg`). Límite
  didáctico de 1 MiB.
* El receptor valida los metadatos, reduce el nombre a un nombre simple
  (`../../etc/x.txt` → `x.txt`) y **nunca** usa una ruta recibida.
* Bloques *stop-and-wait*: cada `BLOCK` espera su `ACK` (8 s, 3 intentos). Un
  bloque repetido se confirma de nuevo sin escribirlo.
* Escritura en `<privado>/.recepcion_tmp/<id>.part`. Al recibir `DONE` se
  comprueban longitud y SHA-256; sólo entonces se mueve a
  `<privado>/Recibidos/` sin sobrescribir archivos existentes.
* **Política ante fallos: no se reanuda.** Si hay desconexión, cancelación o la
  integridad no coincide, se borra el temporal y el registro queda como
  `fallido` o `cancelado`. Para reintentar se envía de nuevo desde el inicio.
* SHA-256 detecta alteraciones, pero **no autentica** al emisor ni cifra. La
  protección real es la del enlace BLE: sin emparejamiento obligatorio, es la
  aceptación explícita del usuario.

## 6. Canal `web` (consulta a través de Bluetooth)

| Tipo | Sentido | Cuerpo |
|---|---|---|
| `REQ` | B → A | `url` (`s` = id de la petición) |
| `RESP` | A → B | `estado: ok` → `http, tipo, texto \| imagen, bytes, urlFinal, redirecciones, ms, fecha` · `estado: error` → `codigo, mensaje, ms, fecha` |

* A responde a un `REQ` repetido con la respuesta guardada, **sin volver a
  consultar la red**. B ignora un `RESP` cuyo id ya respondió o que no conoce.
* Códigos de error: `URL`, `ESQUEMA`, `DOMINIO`, `DESTINO`, `REDIRECCION`,
  `TIPO`, `DEMASIADO_GRANDE`, `TIMEOUT`, `SIN_INTERNET`, `TLS`, `HTTP`,
  `LIMITE`, y en B también `SIN_ENLACE`.
* Política detallada: [CONSULTA_WEB.md](CONSULTA_WEB.md).
