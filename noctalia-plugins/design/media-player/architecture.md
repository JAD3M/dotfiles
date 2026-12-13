# Reproductor de música (`media-player`)

Plugin con dos piezas: un **panel** nuevo (volumen, posición, aleatorio y repetir) y un **widget de barra** de texto que se adapta a barra horizontal y vertical, con marquee para textos largos.

- Id: `local/media-player` · `plugin_api = 51` · dependencias: `playerctl`.
- Base: el reproductor nativo de Noctalia (pestaña Medios). Referencia visual: `mockups/panel.html` y `mockups/bar-widget.html`.
- Estado del diseño: **aprobado por el humano (2026-12-13)**, pendiente de handoff al orquestador.

## Specs (criterios de aceptación)

**Panel**

- **S1** El panel muestra título, artista y álbum de la pista activa, carátula circular y el nombre del reproductor (p. ej. `Spotify`, `Firefox`).
- **S2** Muestra la posición actual y la duración en formato `m:ss` (p. ej. `1:07` y `3:24`), avanzando una vez por segundo mientras `status = "Playing"`.
- **S3** Mover el slider de progreso salta a ese punto de la canción al soltar.
- **S4** Tiene un slider de volumen 0–100 con el porcentaje al lado (p. ej. `40%`), que controla el volumen del reproductor activo.
- **S5** Fila de controles, de izquierda a derecha: repetir, anterior, play/pausa, siguiente, aleatorio. Anterior, play/pausa y siguiente actúan sobre el reproductor activo; el icono de play/pausa refleja `status`.
- **S12** El botón aleatorio alterna el modo aleatorio y se ve resaltado (`selected`) cuando está activo.
- **S13** El botón repetir cicla `Ninguno → Lista → Pista → Ninguno`; resaltado con icono de repetir en Lista y con icono de repetir-una en Pista.
- **S14** Funciona con cualquier reproductor MPRIS (apps de música, navegadores, etc.). Aleatorio y repetir se habilitan solo si el reproductor los soporta; si no, quedan deshabilitados.
- **S6** Sin reproductor activo el panel no muestra ningún texto, tampoco el título `Ahora sonando`: solo carátula vacía y controles deshabilitados. El título aparece cuando hay reproductor.

**Widget de barra**

- **S7** Horizontal: carátula circular pequeña y `Título — Artista` en una línea.
- **S8** Vertical: el mismo texto **rotado -90°**, leído de abajo hacia arriba, con la carátula **abajo**, junto al inicio del texto (igual que en horizontal va a la izquierda); recortado con `…` al alto máximo (`vertical_length`).
- **S15** Si el texto no cabe, se desplaza (marquee) en ambas orientaciones: pausa de 1,5 s al inicio, avanza hasta mostrar el final, pausa de 1,5 s y vuelve al inicio. En vertical el texto se lee de abajo hacia arriba y el marquee lo desliza hacia abajo, igual que en horizontal se desliza hacia la izquierda. Modo configurable: `none`, `always` u `on_hover`.
- **S16** Se puede ocultar la carátula, el texto o elegir qué texto se muestra (ver Ajustes). Con el texto oculto queda solo la carátula; si carátula y texto están ocultos se muestra un icono de música para que el widget no quede vacío.
- **S10** Clic izquierdo abre/cierra el panel; clic derecho alterna play/pausa.
- **S11** Sin reproductor activo (o en `Stopped`) el widget **desaparece** de la barra y vuelve a aparecer cuando hay un reproductor. No muestra ningún texto de "sin reproducción".

No hay textos de estado vacío. Textos de UI (clave → es): `panel.title` → `Ahora sonando`, `panel.volume` → `Volumen`.

## Piezas

| Pieza | Entrada | Qué hace |
| --- | --- | --- |
| `panel` | `[[panel]]` `panel.luau` | UI completa (S1–S6, S12–S14). Sondea el reproductor cada segundo mientras está abierto. |
| `widget` | `[[widget]]` `widget.luau` | Texto en barra (S7, S8, S10, S11, S15, S16). |
| `lib/format.luau` | módulo compartido | `formatTime(ms)` → `m:ss`; `joinArtists(t)`; `trackLabel(player, content)`. |
| `lib/control.luau` | módulo compartido | Único lugar que ejecuta comandos de control (ver tabla siguiente). |
| `lib/art.luau` | módulo compartido | Descarga y cachea la carátula; devuelve ruta local para `ui.image`. |

`panel` y `widget` son **independientes** salvo por `lib/`: se pueden construir en paralelo una vez escrito `lib/`.

## Datos y servicios

| Necesidad | Fuente | Nota |
| --- | --- | --- |
| Pista, estado, posición, duración, carátula | `noctalia.mediaPlayer()` | Solo lectura. `positionMs` avanza solo entre actualizaciones. |
| Anterior / siguiente / play-pausa | `noctalia msg media previous\|next\|toggle` | Vía `noctalia.runAsync` (array de argumentos). |
| Fijar volumen | `noctalia msg media volume-set <0-100>` | Volumen del **reproductor activo**, no del sistema. |
| Leer volumen | `playerctl -p <identidad> volume` | `mediaPlayer()` **no incluye volumen**. Se lee al abrir el panel y tras cada cambio; devuelve 0–1. |
| Leer aleatorio / repetir | `playerctl -p <identidad> shuffle` / `loop` | `On`/`Off` y `None`/`Playlist`/`Track`. Se lee al abrir el panel, al cambiar `trackId` y tras cada clic; no cada segundo. Verificado en Spotify. |
| Cambiar aleatorio / repetir | `playerctl -p <identidad> shuffle Toggle` / `loop <modo>` | Si el reproductor no lo soporta, el comando falla y el botón queda deshabilitado (S14). |
| Saltar a posición | `playerctl -p <identidad> position <segundos>` | No hay `seek` en `noctalia msg`. |
| Carátula | `artUrl` → `noctalia.download(url, cache, cb)` | `ui.image` solo carga archivos locales; si `artUrl` es `file://` se usa directo. |

## Colores y tema

Hereda el tema del shell por completo (ver `design/system.md`, "Adaptación al tema"). Mapa de roles:

| Elemento | Rol |
| --- | --- |
| Fondo del panel | `surface` |
| Pista del slider y botones secundarios activos | `surface_variant` |
| Relleno de slider, título, botón play | `primary` |
| Icono sobre el botón play | `on_primary` |
| Artista, iconos de control | `on_surface` |
| Álbum, tiempos | `on_surface_variant` |
| Controles deshabilitados | `on_surface/0.38` |

Aceptación: **S17** cambiar el tema, el modo claro/oscuro o el fondo de pantalla del shell cambia los colores del panel y del widget sin recargar el plugin.

## Comportamiento por orientación

`barWidget.isVertical()` decide el contenedor:

- Horizontal: `ui.row` con carátula y `ui.label` de una línea con `maxWidth` (`max_width`).
- Vertical: `ui.column` con un `ui.box` de tamaño fijo arriba (ancho = grosor de la barra, alto = `vertical_length`) que contiene el `ui.label` con `rotation = -90`, y debajo la carátula, junto al inicio del texto. La rotación **solo pinta, no cambia el layout**, por eso el tamaño lo fija el contenedor.

## Marquee

El widget de barra **no tiene `onFrameTick`**: solo `update()` con `noctalia.setUpdateInterval(ms)` (mínimo 16 ms). Diseño:

- Intervalo normal 1000 ms. Solo mientras hay texto que desplazar, el estado `status = "Playing"` y el modo lo permite, sube a ~50 ms; al terminar o pausar vuelve a 1000 ms.
- El desplazamiento se aplica con `translateX` (horizontal) o `translateY` (vertical) sobre el texto dentro de un contenedor con `clip`.
- Para saber si el texto no cabe se estima el ancho (`caracteres × ancho de carácter`); la fuente del shell es monoespaciada. Ver riesgo 6.

## Ajustes (`[[setting]]`)

| Clave | Tipo | Defecto | Descripción |
| --- | --- | --- | --- |
| `show_art` | bool | true | Muestra la carátula circular en la barra. |
| `show_text` | bool | true | Muestra el texto. Apagado: solo carátula. |
| `text_content` | select | `title_artist` | `title_artist` (`Título — Artista`), `title` o `artist`. Visible si `show_text`. |
| `marquee` | select | `always` | `none`, `always` o `on_hover`. |
| `marquee_speed` | número | 30 | Píxeles por segundo. |
| `max_width` | número | 220 | Ancho máximo del texto en barra horizontal. |
| `vertical_length` | número | 150 | Alto del texto rotado en barra vertical. |
| `hide_when_paused` | bool | false | Oculta también el widget con el reproductor en pausa. |

## Fuera de alcance (v1)

- Selector de dispositivo de salida y columna de apps (aparecen en la referencia visual).
- Cambio de reproductor (`next-player`).
- Filtrar solo apps de música (se descartó: el plugin acepta cualquier reproductor).

## Riesgos y puntos a probar antes de construir

1. **Rotación en barra vertical** — la dirección ya está decidida (`rotation = -90`, se lee de abajo hacia arriba) y el mockup mostró que el contenedor rotado debe tener tamaño propio. Falta confirmar **en Noctalia** con un spike que `ui.label` rotado dentro de ese contenedor se ve bien y que `clip` recorta bien el texto rotado, incluidos `…` y marquee.
2. **`plugin_api`** — `mediaPlayer()` exige 51; el plugin declara 51 (`PLUGINS.md` ya admite el mínimo por plugin).
3. **Anillo punteado de la carátula del panel** — la referencia lo tiene; no hay prop de borde punteado. Si no se puede, queda un anillo sólido fino (`ui.box` con `border`).
4. **Volumen** — confirmar que `volume-set` y `playerctl volume` hablan del mismo volumen en Spotify y Firefox.
5. **Seek con el slider** — usar `onDragEnd` (no `onChange`) para no lanzar un `playerctl` por cada píxel.
6. **Marquee en la barra** — sin frame tick, una animación a ~20 fps depende de `update()` y de re-renderizar el widget; medir el consumo de CPU y bajar el intervalo si hace falta. Sin API para medir texto, la detección de "no cabe" es una estimación.
7. **Qué reproductor es el activo** — el plugin lee el reproductor activo del shell y no puede elegir otro; si un navegador desplaza a Spotify como activo, se mostrará el navegador.
8. **Fuente del panel** — en el widget de barra la documentación confirma que el texto hereda `font_family`, `font_weight` y la escala de la barra; en el panel no dice qué fuente usa. No se fija `fontFamily` en ninguna parte. Probar con el panel abierto que la fuente coincide con la del resto del shell y, si no, decidir con el humano antes de fijarla.
