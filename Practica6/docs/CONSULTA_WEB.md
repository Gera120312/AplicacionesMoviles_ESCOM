# Consulta web a través de Bluetooth

## Roles

* **A – Intermediario**: tiene Internet, anuncia el servicio web, valida cada
  petición, hace la consulta HTTPS y responde por BLE. Muestra cada solicitud
  con URL, resultado, tiempo, id y si fue duplicada.
* **B – Cliente**: no tiene Wi-Fi ni datos. Busca a A, envía la URL y muestra
  la respuesta. Tiene historial atrás/adelante, favoritos, caché con fecha y el
  botón *Comprobar Internet directo*, que intenta resolver `example.com` para
  demostrar en el video que no tiene conectividad propia.

## Recursos de prueba documentados

| Recurso | URL | Formato | Propósito |
|---|---|---|---|
| Publicación de ejemplo | https://jsonplaceholder.typicode.com/posts/1 | JSON | Respuesta pequeña |
| Lista de pendientes | https://jsonplaceholder.typicode.com/todos?_limit=5 | JSON | Parámetros en la URL |
| Resumen Wikipedia: IPN | https://es.wikipedia.org/api/rest_v1/page/summary/Instituto_Polit%C3%A9cnico_Nacional | JSON | Texto con acentos |
| Frase de GitHub | https://api.github.com/zen | Texto | Texto plano |
| httpbin JSON | https://httpbin.org/json | JSON | JSON anidado |
| httpbin XML | https://httpbin.org/xml | XML | Texto XML |
| Imagen JPEG | https://httpbin.org/image/jpeg | JPEG (~35 KB) | Ampliación: imagen pequeña |
| Redirección permitida | https://httpbin.org/redirect-to?url=https%3A%2F%2Fhttpbin.org%2Fget | JSON | Redirección validada |
| Redirección prohibida | https://httpbin.org/redirect-to?url=https%3A%2F%2Fexample.com%2F | Error `REDIRECCION` | Destino fuera de la lista |
| Respuesta lenta | https://httpbin.org/delay/10 | Error `TIMEOUT` | Tiempo máximo |
| Destino privado | https://192.168.1.1/ | Error `DESTINO` | Red local bloqueada |

## Política del intermediario (`PoliticaWeb`)

| Regla | Valor |
|---|---|
| Esquema | sólo `https` |
| Dominios | `jsonplaceholder.typicode.com`, `es.wikipedia.org`, `api.github.com`, `httpbin.org` (coincidencia exacta) |
| Destinos prohibidos | IP literales (v4/v6), `localhost`, `*.local`, `*.localhost`, puertos distintos de 443, credenciales en la URL |
| Resolución DNS | si el dominio resuelve a loopback, red privada (10/8, 172.16/12, 192.168/16), CGNAT, enlace local, multicast o ULA IPv6, se rechaza |
| Redirecciones | se siguen manualmente, máximo 3; cada `Location` vuelve a pasar la política |
| Tiempo máximo | 8 s por consulta (B espera hasta 20 s la respuesta BLE) |
| Tamaño | 64 KiB de texto o 48 KiB de imagen; se corta la descarga al excederlo |
| Frecuencia | 20 solicitudes por minuto (ventana deslizante) |
| Longitud de URL | 512 caracteres |

## Formatos admitidos y renderizado seguro

* `application/json` → JSON con sangría.
* `text/plain`, `text/xml`, `application/xml` → texto seleccionable.
* `text/html` → texto plano: se eliminan `script` y `style` y todas las
  etiquetas. Nada se ejecuta.
* `image/jpeg`, `image/png` → `Image.memory`; si no decodifica, se muestra un
  aviso.
* Cualquier otro tipo → error `TIPO`.


## Caché

B guarda hasta 30 respuestas correctas con la fecha en que A las obtuvo. La
caché persiste en `SharedPreferences`. Una copia de caché se muestra en un
recuadro ámbar con el texto **“COPIA DE CACHÉ del dd/mm/aaaa hh:mm:ss (no es
una consulta nueva)”**. Una consulta nueva **siempre** intenta pasar por A. Si
no hay enlace, falla con `SIN_ENLACE` y, debajo del error, muestra la copia
identificada si existe. Atrás y adelante usan la caché cuando está disponible.
