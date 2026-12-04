# Torre Pixel

Juego móvil de plataformas en estilo pixel art. El personaje salta solo y el
jugador lo mueve **inclinando el celular** (acelerómetro). El objetivo es subir
lo más alto posible por una torre que llega hasta el espacio.

## Tecnologías

| Paquete | Uso |
|---|---|
| Flutter | Interfaz (menú, HUD, pausa, fin de juego) |
| [Flame](https://pub.dev/packages/flame) | Motor de juego 2D: ciclo de juego, cámara y componentes |
| [sensors_plus](https://pub.dev/packages/sensors_plus) | Lectura del acelerómetro |
| [shared_preferences](https://pub.dev/packages/shared_preferences) | Guardar récord, monedas y aspectos comprados |

Todo el arte se dibuja en código a partir de matrices de píxeles
(`lib/game/sprites.dart`), así que el juego no usa imágenes externas.

## Mecánicas

- **Acelerómetro:** el eje X controla el movimiento horizontal, con un filtro
  paso bajo para suavizar la señal y una zona muerta para que el personaje no
  se deslice solo.
- **Salto automático** al caer sobre una plataforma.
- Si sales por un lado de la pantalla, apareces por el otro.
- **Plataformas:**
  - Pasto: normal.
  - Metal: se mueve de lado a lado.
  - Madera: aguanta un solo salto y luego se rompe.
  - Resorte: da un súper salto.
- **Monedas:** cada una vale 1 punto y además se guarda en tu monedero.
- **Tienda:** con las monedas acumuladas compras aspectos para el personaje:
  Clásico (gratis), Ninja (20), Explorador (40), Robot (75), Rana (100),
  Rey (150) y Dorado (300). Las compras y el aspecto elegido se guardan.
- **Murciélagos** (a partir de 150 m): si les caes encima ganas +25 puntos; si
  te tocan de otra forma, pierdes.
- La dificultad sube con la altura: hay más separación entre plataformas, más
  trampas y enemigos más rápidos.
- El cielo cambia de día a atardecer y luego al espacio con estrellas, con un
  fondo de torre y nubes en paralaje.
- Vibración (háptica) al usar resortes, al pisar enemigos y al perder.
- Pausa automática cuando la app pasa a segundo plano.

**Controles alternativos** (emulador o web sin acelerómetro): mantener
presionada la mitad izquierda o derecha de la pantalla, o usar las flechas o
A/D en el teclado.

## Evidencias

Capturas tomadas en un celular Android real (CPH2791, Android 16) con la
versión release del juego. Para no guardar imágenes en el repositorio, están
hospedadas en el release
[`torre-pixel-evidencias`](https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/tag/torre-pixel-evidencias).

| | | |
|:---:|:---:|:---:|
| <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/01_menu.jpg" width="220"><br>**Menú principal:** récord, monedas acumuladas e instrucciones | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/02_tienda.jpg" width="220"><br>**Tienda:** el aspecto en uso aparece en verde y los que no alcanzan, oscurecidos | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/03_tienda_dorado.jpg" width="220"><br>**Tienda (resto):** Rana, Rey y Dorado |
| <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/04_inicio_partida.jpg" width="220"><br>**Inicio de partida:** HUD con puntos, altura y monedas; plataformas de pasto y metal | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/05_plataforma_madera.jpg" width="220"><br>**Plataforma de madera** (a la izquierda) a 115 m | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/06_atardecer.jpg" width="220"><br>**Atardecer:** a 166 m el cielo se oscurece y aparecen estrellas |
| <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/07_murcielago_resorte.jpg" width="220"><br>**Murciélago y resorte** a partir de 150 m | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/08_fin_de_juego.jpg" width="220"><br>**Fin de juego:** puntos, altura, monedas ganadas y total | <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/09_aspecto_explorador.jpg" width="220"><br>**Aspecto Explorador** en partida |
| <img src="https://github.com/Gera120312/AplicacionesMoviles_ESCOM/releases/download/torre-pixel-evidencias/10_nuevo_record.jpg" width="220"><br>**Nuevo récord:** 385 puntos a 344 m | | |

## Estructura

```
lib/
├── main.dart               # App Flutter, overlays y control táctil
├── game/
│   ├── torre_game.dart     # Lógica: física, colisiones, generación, cámara, puntaje
│   ├── components.dart     # Jugador, plataformas, monedas, murciélagos, fondo
│   ├── skins.dart          # Aspectos del personaje (paletas y precios)
│   └── sprites.dart        # Sprites pixel art definidos como matrices
├── services/save_data.dart # Récord, monedero y aspectos comprados
└── ui/overlays.dart        # Menú, HUD, pausa, fin de juego, tienda
```

## Ejecutar

```bash
flutter pub get
flutter run                 # con un celular Android conectado
flutter build apk --release # APK en build/app/outputs/flutter-apk/
```
