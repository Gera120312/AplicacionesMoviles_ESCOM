# Matriz de pruebas · Práctica 5 (Android)

Llena las columnas **Resultado obtenido**, **Estado** y **Captura** con lo que observes en tu dispositivo o emulador. No marques como aprobado algo que no hayas probado.

**Dispositivo / emulador:** ______________________  
**Versión de Android:** ______________________  
**Versión de la app (commit/etiqueta):** ______________________  
**Backend (URL base):** ______________________ (HTTP local o HTTPS)

| # | Escenario | Pasos | Resultado esperado | Resultado obtenido | Estado | Captura |
|---|---|---|---|---|---|---|
| 1 | Consulta REST (GET de productos) | Inicia sesión → pestaña Inventario | Lista de productos del usuario | | | |
| 2 | Búsqueda pública | Pestaña Buscar → escribir "dune" → Enter | Resultados de Open Library con título y autor | | | |
| 3 | Estado vacío / error | a) Busca "zzzzqqqq" b) Desactiva Wi-Fi y datos y busca un término nuevo | a) "Sin resultados" b) mensaje de error sin cierre | | | |
| 4 | Acceso con Google y cierre de sesión | **No implementado en esta entrega.** Cierra sesión desde el icono de salida | Cierra sesión y vuelve a la pantalla de login | | | |
| 5 | Favoritos | Marca un libro con el corazón → reinicia la app | El favorito sigue marcado | | | |
| 6 | Recomendaciones | Pestaña Para ti con al menos 1 favorito | Lista con criterio explicado | | | |
| 7 | Reinicio de la aplicación | Cierra la app desde recientes → ábrela | Sesión restaurada y datos locales visibles | | | |
| 8 | Consulta offline | Activa modo avión → pestaña Inventario, Favoritos y búsqueda ya hecha | Se muestran datos locales y la barra indica "Sin conexión" | | | |
| 9 | Reconexión y sincronización | Con modo avión crea un producto → desactiva modo avión | El producto se sube y deja de aparecer como pendiente | | | |
| 10 | Administrador (autorizado) | Inicia sesión con cuenta admin → icono de escudo → abre un usuario | Muestra historial y favoritos de ese usuario | | | |
| 11 | Acceso denegado | Inicia sesión con usuario normal e intenta `GET /admin/users` (con curl o Postman) | HTTP 403 con mensaje de acceso denegado | | | |
| 12 | Cambio de cuenta con cambios pendientes | Con modo avión crea un producto → cierra sesión → intenta entrar con otra cuenta | Se bloquea el acceso y se explica que hay cambios pendientes | | | |

## Defectos encontrados

| ID | Escenario | Descripción | Reproducible (sí/no) | Issue de GitHub |
|---|---|---|---|---|
| | | | | |

## Contribuciones

| Integrante | Parte realizada |
|---|---|
| Gerardo Rendón Bibiano | |

## Herramientas de IA utilizadas

Declarar aquí el uso de herramientas de IA (qué herramienta, para qué parte y qué se revisó manualmente).
