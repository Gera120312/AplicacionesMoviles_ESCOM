# Guía para reproducir las sesiones entre dispositivos

## Transportes, sistemas y roles

| Transporte | Anfitrión (periférico GATT) | Cliente (central GATT) | Pares probados |
|---|---|---|---|
| Bluetooth LE GATT | Android | Android | Android 17 ↔ Android 17 (dos emuladores con Bluetooth virtual): duelo, transferencia y consulta web. Ver [MATRIZ_PRUEBAS.md](MATRIZ_PRUEBAS.md#3-pruebas-entre-dos-dispositivos-bluetooth-le-real). |

La misma implementación GATT incluye el anuncio para iOS (nombre local
`P6-XXXX`), el deployment target 15.0 y las descripciones de uso en
`Info.plist`. El transporte es exclusivamente BLE; no se usa Bluetooth Classic.

### Datos medidos del enlace

* Descubrimiento por UUID de servicio: la sala aparece en menos de 10 s.
* Transferencia de 814.3 KB en 204 bloques de 4 KB: 293 s (≈2.8 KB/s) en el
  BLE virtual del emulador.
* Consulta web de 292 B: 515 ms de extremo a extremo. Imagen de 34.8 KB: 7.5 s.

## Opción 1: dos emuladores en una computadora

Requisitos: Android Studio con el emulador 37 o posterior (incluye
`netsimd`, que conecta por Bluetooth a los emuladores del mismo equipo) y
unos 16 GB de RAM.

1. Crea dos AVD (por ejemplo, *Pixel 7* y *Pixel 7 B*) con la misma imagen de
   sistema. Inicia uno con menos memoria si hace falta:
   ```powershell
   emulator -avd Pixel_7_B
   ```
   ```powershell
   emulator -avd Pixel_7 -memory 2048
   ```
2. Instala las apps en ambos:
   ```powershell
   adb -s emulator-5554 install -r Practica6\gestor_archivos\build\app\outputs\flutter-apk\app-x86_64-release.apk
   ```
   (Repite para `emulator-5556` y para `juego_archivos`. Los APK x86_64 se
   generan con `flutter build apk --release --split-per-abi`.)
3. Para la consulta web, quita la red al cliente B:
   ```powershell
   adb -s emulator-5554 shell svc wifi disable
   ```
   ```powershell
   adb -s emulator-5554 shell svc data disable
   ```
4. Para simular la pérdida de Bluetooth:
   ```powershell
   adb -s emulator-5556 shell cmd bluetooth_manager disable
   ```
5. Para mover los sensores del emulador:
   ```powershell
   adb emu sensor set acceleration -6:0:8
   ```

## Opción 2: dos teléfonos

1. Instala `apk/ruta_de_sumas_p6-arm64-v8a.apk` y `apk/gestor_p6-arm64-v8a.apk`
   en ambos teléfonos.
2. Enciende Bluetooth. En Android 11 o anterior, activa también la ubicación
   (el sistema la exige para buscar BLE).
3. Para iOS: abre `ios/Runner.xcworkspace` en Xcode, elige un equipo de firma
   personal y ejecuta en el iPhone.

## Recorridos

### Duelo

1. A: Ruta de Sumas → *Duelo por Bluetooth* → *Crear partida (anfitrión)*.
   Anota el código de sala.
2. B: *Buscar partida (invitado)* → toca la sala → *Conectar*.
3. A acepta. Jueguen turnos alternados.
4. Duplicado: en B, menú ⋮ → *Reenviar última jugada*. A muestra “Jugada
   duplicada ignorada”.
5. Desconexión: en B, menú ⋮ → *Forzar desconexión*. B se reconecta solo y A
   muestra “se reconectó”.
6. Reinicio: cierra la app y vuelve a *Duelo* → *Reanudar*.
7. Salida: retrocede → *Salir*. El otro ve la partida abandonada.

### Transferencia

1. A: Gestor → Bluetooth → *Transferir archivos* → *Hacerse visible*.
2. B: *Buscar dispositivo* → conecta.
3. B: *Enviar archivo* → *Elegir con el selector del sistema* → TXT, JSON, XML
   y JPG. A acepta cada uno. Los recibidos quedan en la carpeta `Recibidos`.
4. *Simular alteración* → envía: A descarta por SHA-256.
5. Cancela a mitad. Después apaga el Bluetooth de A a mitad de un envío.

### Consulta web

1. A (con Internet): Gestor → Bluetooth → *Consulta web* → *Ser intermediario A*.
2. B (sin Wi-Fi ni datos): *Ser cliente B* → *Comprobar Internet directo* →
   conecta a A.
3. Consulta los recursos del catálogo: JSON, imagen, Wikipedia, redirección
   prohibida y respuesta lenta.
4. Apaga el Bluetooth de B y repite una URL visitada: se muestran el error y la
   copia de caché con su fecha.
