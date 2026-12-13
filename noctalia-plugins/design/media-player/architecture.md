# Reproductor de música (`media-player`)

Plugin con dos piezas: un **panel** nuevo (volumen, posición, aleatorio y repetir) y un **widget de barra** de texto que se adapta a barra horizontal y vertical, con marquee para textos largos.

- Id: `local/media-player` · `plugin_api = 52` (rotación, `translate` y `clip` en contenedores lo exigen) · dependencias: `playerctl`; opcional `cava` (solo modo `audio` del anillo).
- Base: el reproductor nativo de Noctalia (pestaña Medios). Referencia visual: `mockups/panel.html` y `mockups/bar-widget.html`.
- Estado: este documento es el diseño objetivo. La v1 ya está implementada y mergeada (`odd/tasks/media-player.md`); lo pendiente es **S27** (la v1 hizo el panel en una columna de 360 px, centrada, en vez del layout ancho) y **S28** (anillo visualizador, opcional, a medir antes de dejarlo activo).

## Specs (criterios de aceptación)

**Panel**

- **S1** El panel muestra título, artista y álbum de la pista activa, carátula circular y el nombre del reproductor (p. ej. `Spotify`, `Firefox`).
- **S2** Muestra la posición actual y la duración en formato `m:ss` (p. ej. `1:07` y `3:24`), avanzando una vez por segundo mientras `status = "Playing"`.
- **S3** Mover el slider de progreso salta a ese punto de la canción al soltar.
- **S4** Fila de volumen: icono de altavoz, slider 0–100 y el porcentaje al final (p. ej. `40%`); controla el volumen del reproductor activo. El texto `Volumen` (`panel.volume`) va como tooltip del icono, no como etiqueta visible.
- **S5** Fila de controles, de izquierda a derecha: repetir, anterior, play/pausa, siguiente, aleatorio. Anterior, play/pausa y siguiente actúan sobre el reproductor activo; el icono de play/pausa refleja `status`.
- **S12** El botón aleatorio alterna el modo aleatorio y se ve resaltado (`selected`) cuando está activo.
- **S13** El botón repetir cicla `Ninguno → Lista → Pista → Ninguno`; resaltado con icono de repetir en Lista y con icono de repetir-una en Pista.
- **S14** Funciona con cualquier reproductor MPRIS (apps de música, navegadores, etc.). Aleatorio y repetir se habilitan solo si el reproductor los soporta; si no, quedan deshabilitados.
- **S27 (pendiente en v1)** El panel sigue `mockups/panel.html` y la sección "Layout del panel": tarjeta ancha de **580 px**, carátula circular a la **izquierda** y, a su derecha, título, artista, álbum y la fila de controles **alineados a la izquierda**.
- **S28 (v2, opcional)** Alrededor de la carátula del panel hay un anillo de 56 barras radiales, como el modo "Anillos" del visualizador de audio nativo. Se anima mientras `status = "Playing"` y queda apagado y quieto en pausa o sin reproductor. Colores `primary` y `secondary`, alternados. Se controla con el ajuste `visualizer` (`off`, `decorative`, `audio`); queda en `off` por defecto **hasta medir el consumo de CPU** (ver "Anillo visualizador" y riesgo 9).
- **S6** Sin reproductor activo el panel no muestra ningún texto, tampoco el título `Ahora sonando`: solo carátula vacía y controles deshabilitados. El título aparece cuando hay reproductor.

**Widget de barra**

- **S7** Horizontal: carátula circular pequeña y `Título — Artista` en una línea.
- **S8** Vertical: el mismo texto **rotado -90°**, leído de abajo hacia arriba, con la carátula **abajo**, junto al inicio del texto (igual que en horizontal va a la izquierda); recortado con `…` al largo máximo (`max_length`).
- **S15** Si el texto no cabe, se desplaza (marquee) en ambas orientaciones: pausa de 1,5 s al inicio, avanza hasta mostrar el final, pausa de 1,5 s y vuelve al inicio. En vertical el texto se lee de abajo hacia arriba y el marquee lo desliza hacia abajo, igual que en horizontal se desliza hacia la izquierda. Ajuste `title_scroll`: `none`, `always` u `on_hover`.
- **S16** Se puede ocultar la carátula, el texto o elegir qué texto se muestra (ver Ajustes). Con el texto oculto queda solo la carátula; si carátula y texto están ocultos se muestra un icono de música para que el widget no quede vacío.
- **S10** Clic izquierdo abre/cierra el panel; clic derecho alterna play/pausa.
- **S11** Sin reproductor activo (o en `Stopped`) el widget **desaparece** de la barra y vuelve a aparecer cuando hay un reproductor. No muestra ningún texto de "sin reproducción".

No hay textos de estado vacío. Textos de UI (clave → es): `panel.title` → `Ahora sonando`, `panel.volume` → `Volumen`.

## Piezas

| Pieza | Entrada | Qué hace |
| --- | --- | --- |
| `panel` | `[[panel]]` `panel.luau` | UI completa (S1–S6, S12–S14, S27). Sondea el reproductor cada segundo mientras está abierto. |
| `widget` | `[[widget]]` `widget.luau` | Texto en barra (S7, S8, S10, S11, S15, S16). |
| `lib/format.luau` | módulo compartido | `formatTime(ms)` → `m:ss`; `joinArtists(t)`; `trackLabel(player, content)`. |
| `lib/control.luau` | módulo compartido | Único lugar que ejecuta comandos de control (ver tabla siguiente). |
| `lib/visualizer.luau` | módulo del panel | Genera las 56 barras del anillo y calcula su altura según el modo (S28). |
| `lib/art.luau` | módulo compartido | Descarga y cachea la carátula; devuelve ruta local para `ui.image`. |

`panel` y `widget` son **independientes** salvo por `lib/`: se pueden construir en paralelo una vez escrito `lib/`.

## Datos y servicios

| Necesidad | Fuente | Nota |
| --- | --- | --- |
| Pista, estado, posición, duración, carátula | `noctalia.mediaPlayer()` | Solo lectura. `positionMs` avanza solo entre actualizaciones. `<bus>` = `busName` sin el prefijo `org.mpris.MediaPlayer2.`; `playerctl -p` no acepta `identity`. |
| Anterior / siguiente / play-pausa | `noctalia msg media previous\|next\|toggle` | Vía `noctalia.runAsync` (array de argumentos). |
| Fijar volumen | `noctalia msg media volume-set <0-100>` | Volumen del **reproductor activo**, no del sistema. |
| Leer volumen | `playerctl -p <bus> volume` | `mediaPlayer()` **no incluye volumen**. Se lee al abrir el panel y tras cada cambio; devuelve 0–1. |
| Leer aleatorio / repetir | `playerctl -p <bus> shuffle` / `loop` | `On`/`Off` y `None`/`Playlist`/`Track`. Se lee al abrir el panel, al cambiar `trackId` y tras cada clic; no cada segundo. Verificado en Spotify. |
| Cambiar aleatorio / repetir | `playerctl -p <bus> shuffle Toggle` / `loop <modo>` | Si el reproductor no lo soporta, el comando falla y el botón queda deshabilitado (S14). |
| Saltar a posición | `playerctl -p <bus> position <segundos>` | No hay `seek` en `noctalia msg`. |
| Espectro de audio (modo `audio`) | `cava` con salida ASCII cruda vía `noctalia.runStream(cmd, onLine)` | Los plugins **no tienen API de espectro**; hace falta `cava` instalado. Se inicia al abrir el panel y se detiene al cerrarlo. Sin `cava`, el anillo cae a modo `decorative`. |
| Carátula | `artUrl` → `noctalia.download(url, cache, cb)` | `ui.image` solo carga archivos locales; si `artUrl` es `file://` se usa directo. |

## Colores y tema

Hereda el tema del shell por completo (ver `design/system.md`, "Adaptación al tema"). Mapa de roles:

| Elemento | Rol |
| --- | --- |
| Barras del anillo, alternadas | `primary` y `secondary` |
| Fondo del panel | `surface` |
| Chip del reproductor, carátula vacía, separador | `surface_container` (`surface_variant` está retirado desde el nivel 43) |
| Slider (estilo nativo del tema, sin props de color), título, botón play | `primary` |
| Icono sobre el botón play | `on_primary` |
| Artista, iconos de control | `on_surface` |
| Álbum, tiempos | `on_surface_variant` |
| Controles deshabilitados | `on_surface/0.38` |

Aceptación: **S17** cambiar el tema, el modo claro/oscuro o el fondo de pantalla del shell cambia los colores del panel y del widget sin recargar el plugin.

## Layout del panel

Referencia: `mockups/panel.html`, artboard 1. Medidas en px lógicos.

- `[[panel]]`: `width = 580`, `height = "content"`, sigue `placement = "attached"` (S23). Fondo `surface`, padding 20, separación 16 entre bloques.
- **Encabezado** (solo con reproductor): título `Ahora sonando` a la izquierda, chip con el nombre del reproductor a la derecha.
- **Bloque principal**: fila con la carátula a la izquierda y una columna a la derecha, centrada verticalmente y con todo **alineado a la izquierda**.
  - Carátula: círculo de 132, borde sólido de 2 en `primary` (el borde punteado no es posible). Vacío: círculo `surface_container`. Con `visualizer` distinto de `off` (S28) el anillo rodea la carátula (176 en total) y sustituye ese borde.
  - Columna: título (18, negrita, `primary`), artista (14, `on_surface`), álbum (12, `on_surface_variant`), y 14 más abajo la fila de controles (separación 10, alineada a la izquierda): repetir, anterior, play/pausa (48), siguiente, aleatorio.
- **Progreso**: tiempo actual (ancho 40), slider que ocupa el resto, duración (ancho 40).
- Separador.
- **Volumen**: icono de altavoz, slider, porcentaje (ancho 40). Ver S4.
- Sin reproductor: sin encabezado, sin tiempos ni porcentaje, carátula vacía, controles y sliders deshabilitados.

## Comportamiento por orientación

`barWidget.isVertical()` decide el contenedor:

- Horizontal: `ui.row` con carátula y `ui.label` de una línea con `maxWidth`.
- Vertical: `ui.column` con un `ui.box` de tamaño fijo arriba (ancho = grosor de la barra, alto = `max_length`) que contiene el `ui.label` con `rotation = -90`, y debajo la carátula, junto al inicio del texto. La rotación **solo pinta, no cambia el layout**, por eso el tamaño lo fija el contenedor.

## Anillo visualizador (panel) — opcional, v2 (S28)

Objetivo: poder **medir** el costo de animarlo desde Luau antes de decidir si queda activo. El Gentleman ya quitó la rotación de la carátula del *widget de barra* por CPU (L16), pero ese widget se anima siempre; el anillo vive en el panel, que solo anima mientras está abierto y reproduciendo, así que el costo debería ser menor. No está medido.

- Son 56 `ui.box` finos colocados alrededor de la carátula. Cada barra usa `rotation` (ángulo), `translateY` (radio) y `scaleY` (altura): estas props **solo pintan y no recalculan el layout**, así que animarlas en cada frame es barato.
- El panel sí tiene `onFrameTick` (`panel.setNeedsFrameTick(true)`), que se activa solo con el panel abierto y `status = "Playing"`. Todo el anillo gira lento y se detiene en pausa.
- Modo `decorative`: la altura sale de una función del tiempo; **no reacciona al audio** (es honesto decirlo en los ajustes).
- Modo `audio`: la altura sale de las 56 bandas de `cava`, suavizadas entre frames.
- Solo en el panel: el widget de barra no tiene `onFrameTick`.
- Medición (condición para activarlo por defecto): `top`/`pidstat` de `noctalia` con el panel abierto y reproduciendo, con `visualizer = off`, `decorative` y `audio`; reportar los tres números. Si `decorative` o `audio` suma más de unos pocos puntos sobre `off`, el valor por defecto sigue siendo `off`.

## Marquee

El widget de barra **no tiene `onFrameTick`**: solo `update()` con `noctalia.setUpdateInterval(ms)` (mínimo 16 ms). Diseño:

- Intervalo normal 1000 ms. Mientras hay texto que desplazar, `status = "Playing"` y el modo lo permite, baja a 16 ms (el mínimo permitido; es lo implementado en v1); al terminar o pausar vuelve a 1000 ms. **Pendiente de medir:** a 16 ms `noctalia` ronda el 40 % de CPU reproduciendo, y 50 ms es la alternativa a probar (riesgo 6). Hasta decidirlo, no dar 16 ms por valor definitivo.
- El desplazamiento se aplica con `translateX` sobre el texto dentro de un contenedor con `clip`; en vertical ese contenedor está rotado -90°, así que el mismo `translateX` desliza el texto hacia abajo.
- Para saber si el texto no cabe se estima el ancho (`caracteres × ancho de carácter`); la fuente del shell es monoespaciada y mide 8 px por carácter con el tamaño por defecto (con `font_size` fijo se escala, ≈0,6 × el tamaño). Es una estimación, no una medida.

## Ajustes (`[[widget.setting]]`)

Implementados como los del widget nativo `media` (L14 del orquestador). Todos viven en el diálogo del widget.

| Clave | Tipo | Defecto | Descripción |
| --- | --- | --- | --- |
| `show_art` | bool | true | Muestra la carátula en la barra. |
| `show_text` | bool | true | Muestra el texto. Apagado: solo carátula. |
| `text_content` | select | `title_artist` | `title_artist`, `title` o `artist`. |
| `font_size` | int | 0 | Tamaño del texto; 0 = el de la barra. |
| `art_size` | int | 20 | Tamaño de la carátula (12–48). |
| `circular_album_art` | bool | true | Carátula circular o con el radio de la barra. |
| `title_scroll` | select | `always` | `none`, `always` u `on_hover`. |
| `marquee_speed` | int | 30 | Píxeles por segundo. |
| `min_length` / `max_length` | int | 80 / 140 | Largo mínimo y máximo del widget entero. |
| `hide_when_no_media` | bool | true | Oculta el widget sin reproductor. |
| `hide_when_idle` | bool | false | Oculta también en pausa. |

Nombres que cambiaron respecto al primer diseño: `marquee` → `title_scroll`; `max_width` y `vertical_length` → `max_length` (más `min_length`); `hide_when_paused` → `hide_when_idle`; `marquee_speed` sigue igual.

Además: la rueda sobre el widget sube y baja el volumen del reproductor 5 % por paso (el shell agrega `enable_scroll`). Ajuste del panel (S28, v2): `visualizer` — `off` (defecto), `decorative` (animación propia, no reacciona al audio) o `audio` (barras que siguen el audio vía `cava`; si `cava` no está instalado cae a `decorative`).

## Fuera de alcance (v1)

- Selector de dispositivo de salida y columna de apps (aparecen en la referencia visual).
- Cambio de reproductor (`next-player`).
- Filtrar solo apps de música (se descartó: el plugin acepta cualquier reproductor).
- Rotar la carátula en el widget de barra (se quitó por CPU, L16).

## Riesgos

**Resueltos en la v1**

1. Rotación en barra vertical: se ve bien y `clip` recorta bien (L11).
2. `plugin_api`: 52.
3. Anillo punteado: no es posible; borde sólido.
4. Volumen: `volume-set` y `playerctl volume` son el mismo volumen del reproductor, escala 0–100 y 0–1 (L7).
5. Seek: `onDragEnd` y arrastres cortos resueltos (S25).
8. Fuente del panel: coincide con la del shell (L11).

**Abiertos**

6. **CPU del marquee** — con el intervalo de 16 ms `noctalia` ronda el 40 % de CPU reproduciendo (L16 del orquestador). Medir con 50 ms y decidir con el humano si se cambia el intervalo. La detección de "no cabe" sigue siendo una estimación (8 px por carácter).
7. **Qué reproductor es el activo** — el plugin lee el activo del shell; si un navegador desplaza a Spotify, se muestra el navegador.
9. **Animación del anillo (S28)** — 56 nodos con `rotation`/`scaleY` actualizados por frame desde Luau re-renderizan el árbol del panel en cada frame. Medir el CPU en los tres modos (ver "Anillo visualizador"). Confirmar además que `cava` + `runStream` entrega datos con baja latencia y se cierra al cerrar el panel (sin procesos huérfanos).
10. **Layout del panel** — comprobar que la tarjeta ancha de 580 px queda bien pegada a la barra (S23) en barra lateral y en barra horizontal.
