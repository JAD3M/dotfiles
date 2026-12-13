# media-player — plugin de reproductor de música para Noctalia

Feature: plugin `local/media-player` (panel + widget de barra) según `design/media-player/architecture.md`, aprobado por el humano.
Rama: `feat/media-player` (repo `~/dotfiles`). Leé hasta `## Log` antes de editar.

## Specs

Fuentes obligatorias: `design/media-player/architecture.md` (tablas de Piezas, Datos y servicios, Colores, Orientación, Marquee, Ajustes, Fuera de alcance, Riesgos), `design/system.md`, `design/media-player/mockups/*.html`, `PLUGINS.md` y la referencia base https://docs.noctalia.dev/noctalia/v5.7.0/plugins/development/.
Los `S#` citan textualmente `architecture.md`.

**Panel**

- **S1** El panel muestra título, artista y álbum de la pista activa, carátula circular y el nombre del reproductor (p. ej. `Spotify`, `Firefox`).
- **S2** Muestra la posición actual y la duración en formato `m:ss` (p. ej. `1:07` y `3:24`), avanzando una vez por segundo mientras `status = "Playing"`.
- **S3** Mover el slider de progreso salta a ese punto de la canción al soltar.
- **S4** Tiene un slider de volumen 0–100 con el porcentaje al lado (p. ej. `40%`), que controla el volumen del reproductor activo.
- **S5** Fila de controles, de izquierda a derecha: repetir, anterior, play/pausa, siguiente, aleatorio. Anterior, play/pausa y siguiente actúan sobre el reproductor activo; el icono de play/pausa refleja `status`.
- **S6** Sin reproductor activo el panel no muestra ningún texto: carátula vacía y controles deshabilitados. *(Decisión del humano, L2: el título `Ahora sonando` también se oculta sin reproductor.)*
- **S12** El botón aleatorio alterna el modo aleatorio y se ve resaltado (`selected`) cuando está activo.
- **S13** El botón repetir cicla `Ninguno → Lista → Pista → Ninguno`; resaltado con icono de repetir en Lista y con icono de repetir-una en Pista.
- **S14** Funciona con cualquier reproductor MPRIS (apps de música, navegadores, etc.). Aleatorio y repetir se habilitan solo si el reproductor los soporta; si no, quedan deshabilitados.

**Widget de barra**

- **S7** Horizontal: carátula circular pequeña y `Título — Artista` en una línea.
- **S8** Vertical: el mismo texto **rotado -90°**, leído de abajo hacia arriba, con la carátula **abajo**, junto al inicio del texto (igual que en horizontal va a la izquierda); recortado con `…` al alto máximo (`vertical_length`).
- **S15** Si el texto no cabe, se desplaza (marquee) en ambas orientaciones: pausa de 1,5 s al inicio, avanza hasta mostrar el final, pausa de 1,5 s y vuelve al inicio. En vertical el texto se lee de abajo hacia arriba y el marquee lo desliza hacia abajo, igual que en horizontal se desliza hacia la izquierda. Modo configurable: `none`, `always` u `on_hover`.
- **S16** Se puede ocultar la carátula, el texto o elegir qué texto se muestra (ver Ajustes). Con el texto oculto queda solo la carátula; si carátula y texto están ocultos se muestra un icono de música para que el widget no quede vacío.
- **S10** Clic izquierdo abre/cierra el panel; clic derecho alterna play/pausa.
- **S11** Sin reproductor activo (o en `Stopped`) el widget **desaparece** de la barra y vuelve a aparecer cuando hay un reproductor. No muestra ningún texto de "sin reproducción".

**Común**

- **S17** cambiar el tema, el modo claro/oscuro o el fondo de pantalla del shell cambia los colores del panel y del widget sin recargar el plugin.
- **S18** "No hay textos de estado vacío. Textos de UI (clave → es): `panel.title` → `Ahora sonando`, `panel.volume` → `Volumen`." Todo texto visible va en `translations/es.json` con clave (`design/system.md`).
- **S19** Ajustes `[[setting]]` exactamente como la tabla "Ajustes" de `architecture.md`: `show_art`, `show_text`, `text_content`, `marquee`, `marquee_speed`, `max_width`, `vertical_length`, `hide_when_paused`, con sus tipos y defectos. *(Reemplazado por S26 (L14): los ajustes del widget están en `[[widget.setting]]` con las claves del widget nativo `media`; `marquee`→`title_scroll`, `max_width`+`vertical_length`→`max_length`, `hide_when_paused`→`hide_when_idle`; nuevos `min_length`, `rotate_album_art`, `circular_album_art`, `hide_when_no_media`, `art_size`, `font_size`. "Habilitar scroll" (`enable_scroll`) lo agrega el shell solo, como muestra la primera captura de L14.)*
- **S20** Id `local/media-player` · `plugin_api = 51` *(corregido a 52 por L6/L9)* · dependencias: `playerctl`. Pasa `noctalia plugins lint`.

**Pulido (L12)**

- **S21** "al momento de dar pause [...] cambia el icono ahi mismo": el panel refleja cambios de estado (play/pausa, pista, tiempos, aleatorio/repetir) sin cerrarlo y volver a abrirlo.
- **S22** El texto del widget nunca hace "salto de linea" al pausar o pasar de canción: siempre una sola línea (horizontal y vertical).
- **S23** El panel "sale como pegado y bonito como si fuera parte de la barra", no "separado y como si fuera una ventana". Regla para todos los plugins de barra en `PLUGINS.md`.
- **S24** "Agrega configuraciones para modificar el tamaño de la caratula el texto y el plugin en si si es mas ancho o mas corto o reducir el tamaño".
- **S25** Un arrastre corto del slider de progreso (1 s o menos) también salta a ese punto al soltar.
- **S26** El widget ofrece los ajustes del widget nativo de medios de las capturas de L14 (scroll, rotar portada, carátula circular, longitud mínima y máxima, tamaño de carátula, desplazamiento del título, ocultar sin medios, ocultar inactivo), implementados como los implementa ese widget.

## Tasks

| ID | Specs | Ruta | Estado | Commit |
| --- | --- | --- | --- | --- |
| T1 | S4, S14, riesgo 4 | inline: spikes `volume-set` vs `playerctl volume` y shuffle/loop (L7); rotación y fuente pasan a T5 (L8) | hecho | — |
| T2 | S18, S19, S20, base de S2/S14 | inline: `plugin.toml`, `translations/es.json` + `en.json` (lint exige `en.json`), `lib/format.luau`, `lib/control.luau`, `lib/art.luau` | hecho (lint: solo faltan `panel.luau`/`widget.luau`) | ver L10 |
| T3 | S1–S6, S12–S14, S17 (panel) | worker A (paralelo con T4): `panel.luau` | hecho (lint ok; vivo: L11) | ver L11 |
| T4 | S7, S8, S10, S11, S15, S16, S17 (widget) | worker B (paralelo con T3): `widget.luau` | hecho (lint ok; vivo: L11) | ver L11 |
| T5 | S1–S20 | inline: lint + validación en vivo por `S#` con capturas de pantalla; el humano confirma lo visual | pendiente | — |
| T6 | S23 | inline: `[[panel]] placement = "attached"`, `position = "auto"`, `open_near_click`, `[widget.actions] left = "panel-toggle local/media-player:panel"` (patrón de `jrohland/claudecode`); regla en `PLUGINS.md` | hecho (lint ok; vivo pendiente) | — |
| T7 | S21 | worker C (paralelo con T8): `panel.luau` se actualiza en vivo | hecho (ticks en log) | d7eeef8 |
| T8 | S22, S24 | worker D (paralelo con T7): `widget.luau` una sola línea + ajustes de tamaño (`plugin.toml` settings, `translations/*.json`) | hecho (una línea vista en vivo) | d7eeef8 |
| T9 | S2, S3, S21 | worker E (paralelo con T10): la barra de tiempo del panel avanza sin congelarse | hecho (log + capturas 2:44→2:53) | ver commit fix(noctalia): unfreeze |
| T10 | S15, S22 | worker F (paralelo con T9): el widget desplaza el texto completo en vez de cortarlo con `…` | hecho (14 capturas: llega a "Linkin Park" sin `…`) | ver commit fix(noctalia): unfreeze |
| T11 | S25 | worker G: arrastre corto del slider también salta (eco ajustado al paso) | hecho (log: ecos ignorados, tiempo avanza; arrastre real lo confirma el humano) | ver commit feat(noctalia): native media |
| T12 | S26 | worker H: ajustes del widget como el nativo `media`, en `[[widget.setting]]`; `onScroll` = volumen ±5 % | hecho (lint ok; widget renderiza; rotación/scroll/radio no vistos en vivo) | ver commit feat(noctalia): native media |
| T13 | S15, S26 | worker I: causa = `max_length` 220 de 0965a79 (visible ~146 px); ahora `max_length` = widget entero, defecto 140; rotación a 16 ms con modelo cacheado (57–60 fps, CPU ~35 % → ~45 %) | hecho (capturas: texto se desplaza hasta "…Linkin Park") | ver commit fix(noctalia): restore marquee |
| T14 | S8, S15 | worker J: `isVertical()` devuelve false desde el callback de descarga de carátula → se reutiliza la orientación del último `update()`; `onHover` recibe "true"/"false" (ya funcionaba con `on_hover` forzado), se acepta también booleano | hecho (log: 0 árboles horizontales en 8 saltos; hover desplaza con el modo forzado) | ver commit fix(noctalia): keep vertical |
| T15 | S12, S13, S21 | worker K: Spotify actualiza shuffle/loop ~100–300 ms después del comando y la relectura inmediata traía el valor viejo; ahora clic optimista + guardia de lecturas viejas + relectura cada 2 s con el panel abierto | hecho (log: render inmediato y convergencia; cambios externos detectados) | ver commit fix(noctalia): optimistic shuffle |

Checks: no hay runner de Luau instalado (`luau`/`lune` ausentes), así que test-first no aplica; la verificación es `noctalia plugins lint media-player` más validación en vivo por `S#` (habilitar con `noctalia msg plugins`, capturas con la herramienta de pantalla).
Entrega: pronóstico ~700 líneas autoradas (> 400): estrategia `ask-on-risk`; se decide recién cuando el humano pida publicar. Commits solo de `design/media-player/`, `odd/tasks/media-player.md` y `media-player/` (L3).

## Log

- **L1** (pedido original): "como primer plugin voy a crear un plugin de reproductor de musica algo sensillo que controle el audio de por ejemplo spotify o solo la musica" — luego "listo media-player" con el diseño en `design/media-player/`.
- **L2** Pregunta: ¿`panel.title` → `Ahora sonando` se oculta sin reproductor? Respuesta del humano: "Se oculta también".
- **L3** Pregunta: ¿qué commitear en `feat/media-player`? Respuesta: "Solo media-player" (no commitear `translator-es-en/`, `PLUGINS.md` ni `design/system.md`).
- **L4** Pregunta: ¿cómo validar en vivo? Respuesta: "Yo habilito y capturo pantalla" (el orquestador habilita el plugin y captura pantalla; el humano confirma lo visual).
- **L5** Rama `feat/media-player` creada desde `master`. `playerctl` en `/usr/bin/playerctl`, Noctalia v5.7.0.
- **L6** Explorador (docs v5.7.0, ver respuesta de `gentle-ai-explore`): `rotation`/`translateX/Y`/`clip` en contenedores exigen `plugin_api = 52` (no 51); tipos de setting son `int`/`double` (no "número"); visibilidad condicional = `visible_when = { key = "show_text", values = ["true"] }`; `surface_variant` retirado en nivel 43 (`surface_container` u `outline_variant`); `ui.slider` no documenta props de color; `noctalia.download(url, dest, cb)` con `cb(ok: boolean)` y sin cache propio; `ui.image` circular = `radius` = mitad del tamaño; `mediaPlayer()` devuelve `nil` sin reproductor, `artists` es tabla, `lengthMs`, `busName`, `identity`; `require("./lib/x.luau")` desde nivel 22; `[widget.actions]` puede pisar `onRightClick`.
- **L7** Spike T1 (riesgo 4, verificado): `noctalia msg media volume-set 44` cambió solo el reproductor activo (firefox 1.0 → 0.44, spotify sin cambio); `playerctl -p firefox volume` leyó 0.44: mismo volumen, escala 0–1. Restaurado a 1.0. Shuffle: `playerctl -p spotify shuffle Toggle` exit 0; en firefox exit 1 (`No existe la propiedad «Shuffle»`); `playerctl -p firefox shuffle` (lectura) imprime `No player could handle this command` → S14 se detecta por exit code. `-p` necesita el nombre de bus (`spotify`, `firefox.instance_1_54695`), no `identity`: derivarlo de `busName` quitando `org.mpris.MediaPlayer2.`.
- **L9** Decisiones del humano: `surface_variant` → "surface_container (Recommended)"; colores de slider → "Slider nativo del tema" (sin props de color en `ui.slider`); si la rotación -90° falla en el spike → "Parar y rediseñar" (frenar T4 vertical y volver al agente de diseño). Correcciones técnicas del orquestador sobre el diseño: `plugin_api = 52`, `int` en ajustes numéricos, `visible_when`, `-p` desde `busName`, `download(url, dest, cb)` con cache propia en el directorio de datos del plugin.
- **L10** T2: `noctalia plugins lint media-player` exigió `max_height` con `height = "content"` y `translations/en.json`; corregido. Queda solo "entry 'widget'/'panel' points at a missing file" (T3/T4) y avisos de ajustes sin leer. `noctalia.pluginDataDir()` y `noctalia.fileExists(path)` verificados en la doc runtime-api.
- **L11** T5 en vivo (barra vertical a la derecha, HDMI-A-1; la disposición real vive en `~/.local/state/noctalia/settings.toml`, no en `config.toml`): widget agregado como `[widget.media_player_local] type = "local/media-player:widget"` al inicio de `end` (backup `/tmp/noctalia-settings.toml.bak-media-player`; `config.toml` restaurado desde `/tmp/noctalia-config.toml.bak-media-player`). Observado con capturas: S8 ok (texto rotado -90° de abajo hacia arriba, carátula abajo, recorte correcto: riesgo 1 resuelto); S15 ok (pausa, desliza hacia abajo hasta "Linkin Park", pausa, vuelve desplazándose); S16 parcial (carátula + texto `title_artist`); S1, S2, S4 (45% = spotify 0.451), S5 ok en el panel; S13 ok (resaltado en Lista e icono repeat-once en Pista); riesgo 8 ok (la fuente del panel coincide con la del shell). S10 clic izquierdo: el log muestra `panel manager: opened "local/media-player:panel"` a las 06:57:15 sin comando del orquestador. Pendiente de confirmación del humano: S3 (arrastre), S4 (mover volumen), S6/S11 (sin reproductor), S10 clic derecho, S12 (aleatorio resaltado), S14 (Firefox deshabilita aleatorio/repetir), S16 resto de ajustes, S17 (cambio de tema).
- **L12** (humano, 2026-12-13): "okey como base esta bien ahora solo falta pulirlo y bastante...
1. el plugin no actualiza el estilo de por ejemplo al momento de dar pause no cambia el icono ahi mismo. tengo que salir de el plugin y volver a presionarlo para notar que cambio.
2. el texto falla al momento de pausar o pasar de cancion este como que hace un salto de linea
3. esto es tema de diseño y de hecho hay que anotarlo en plugins... todos los plugins que sean de la barra tienen que salir como este plugin de ejemplo: [...] no se si notas que se nota que sale como pegado y bonito como si fuera parte de la barra. investiga como los plugins se despliegan con la barra. aqui te muestro como se muestra nuestro plugin [...] separado y como si fuera una ventana...
4. Agrega configuraciones para modificar el tamaño de la caratula el texto y el plugin en si si es mas ancho o mas corto o reducir el tamaño"
(Capturas: texto vertical partido en dos líneas "Faint — Linkin / Park" y "mejor / configuración de"; panel de ejemplo pegado a la barra vertical; nuestro panel flotando separado.)
- **L13** (humano): "1. la barra de el tiempo sigue congelada. logro ver que se mueve un segundo pero despues se queda congelada. 2. [...] veo que esta cortando los nombres de las canciones y bandas. se supone que la funcion de desplazamiento que agregamos es para poder solucionar eso de evitar cortar los nombres." (Capturas: panel en `0:08` mientras Spotify va por `0:25`; widget vertical `jure.09 — Linki…` cortado con `…` y sin desplazarse.)
- **L14** (humano): "hay que arreglar ese detalle de arrastre corto por que si se nota algo. 1. [...] agrega estas configuraciones: [...] busca como las implementa el plugin de repdroductor de musica de "multimedia" ese plugin okey?" (Capturas del diálogo de ajustes del widget nativo de medios: "Habilitar scroll — Permitir acciones de desplazamiento con la rueda del ratón y el panel táctil en este widget"; "Rotar la portada del álbum — Girar la portada circular del álbum mientras se reproduce el contenido multimedia"; "Circular Album Art — Draw the album artwork as a full circle instead of using the bar capsule radius"; "Longitud mínima — Longitud mínima del widget en píxeles" (80); "Longitud máxima — Longitud máxima del widget en píxeles" (220); "Tamaño de la carátula — Tamaño de la carátula multimedia en píxeles" (36); "Desplazamiento del título — Cuándo debe desplazarse el título del widget" (Al pasar el cursor); "Ocultar cuando no haya medios — Ocultar el widget de medios cuando no haya ningún reproductor MPRIS activo"; "Ocultar cuando está inactivo — Ocultar el widget mientras el reproductor MPRIS activo está en pausa o detenido".)
- **L15** (humano): "okey el texto ya no se mueve osea ya no se desplaza... y la caratula se mueve bien cuando rota pero rota muy como lento bueno no lento creo que es un problema de optimizacion. actualmente las dos caratulas de los dos plugins estan rotando pero la de hasta abajo rota mas fluido y mejor que la nuestra. verifica y investiga como solucionarlo. tambien verifica por que el texto ya no se desplaza. si es por que agregamos configuraciones que no iban estaria bien que me lo dijieras" (Capturas: reproduciendo, widget vertical muestra "With You — Link" cortado sin desplazarse; en pausa se ve "With You — Linkin Park" completo; el widget nativo `media` abajo de la barra rota su carátula más fluido.)
- **L16** (humano): "okey por el momento quitemos la funcion de rotar el album. evitemos que el cpu se sature por querer esa funcion... no vale la pena". Se quitó `rotate_album_art` (S26 sin rotación). Medición tras quitarla: CPU de `noctalia` ~5–9 % en pausa y ~39–43 % reproduciendo (el marquee sigue a 16 ms y los visualizadores de audio de escritorio también animan mientras suena).
- **L17** (humano): "1. al momento de desplazar varias canciones este como que cambia entre horizontal y vertical y este mini bug o proceso dura apenas un segundo pero es incodomo visualmente ver que se desacomoda y vuelve acomodarse... 1.1 el flujo es: cambio de cancion una y otra vez y de rato el widget cambia por un segundo de orientacion y se vuelve horizontal y despues cambia y se va a vertical. el cambio es de apenas un segundo o incluso menos... 2. la funcion de desplazamiento de titulo sigue presentando erroes principalemente en: 2.1. al pasar el cursor. No funciona literlamente." (Capturas: en la barra vertical el texto aparece un instante horizontal "s Off \\" y luego vuelve a vertical "es Off You — Crun".)
- **L18** (humano): "volvi a verificar el error de los botones de modo aleatorio y modo repeticion y siguen fallando... presiono el boton de aleatorio y este no se apaga ni se enciende hasta que salgo de el widget y vuelvo a entrar y ahora si se ve actualizado. todos los demas botones si funcionan a la perfeccion pero esos dos siguen sin funcionar correctamente." (Video en ~/Vídeos/2026-12-13 08-27-31.mp4, fuera del proyecto; no se abrió.)
- **L8** Spikes de rotación (riesgo 1) y fuente del panel (riesgo 8) se hacen en T5 con el plugin real: requieren el widget en la barra y el panel abierto.
