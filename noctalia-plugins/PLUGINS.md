# Plugins de Noctalia — Reglas de trabajo

Reglas para construir plugins de Noctalia en este repo con dos agentes:
un **agente de diseño** (Claude Code) y un **orquestador** (el Gentleman, Pi) que delega la implementación.

**Idioma**: todos los `.md` de este proyecto se escriben en español.

## Roles

| Rol | Se encarga de | No toca |
| --- | --- | --- |
| Agente de diseño (Claude Code) | Arquitectura y mockups en `design/<slug>/` | Código del plugin (`plugin.toml`, `*.luau`) |
| Orquestador (el Gentleman) | Spec en `odd/tasks/<slug>.md`, delegación, verificación, commits | Decisiones de diseño |
| Programadores (subagentes) | Código del plugin dentro de sus superficies de edición permitidas | Nada fuera de esas superficies |
| Humano | Aprobar el diseño, decir "listo", push/PR | — |

## Flujo

1. El agente de diseño deja el diseño en `design/<slug>/` (formato gentle-design: artboards HTML + `design/system.md`).
2. El humano le avisa al orquestador `listo` con el `<slug>`.
3. El orquestador lee el diseño y escribe `odd/tasks/<slug>.md`, citando los requisitos textualmente como `S#`.
4. Los huecos o contradicciones del diseño se le preguntan al humano antes de escribir código.
5. Los programadores implementan tarea por tarea con superficies de edición acotadas; las unidades independientes y pesadas pueden correr en paralelo.
6. Todo plugin pasa `noctalia plugins lint <path>`; el trabajo de alto riesgo además lleva un verificador independiente y la review nativa.
7. El trabajo entra como commits chicos (Conventional Commits) en una rama de feature. Push y PR los decide el humano.

## Qué tiene que incluir el diseño

- **Arquitectura escrita**: partes del plugin, puntos de entrada (prefijo del launcher, widget de barra, panel), datos que maneja, servicios externos que llama.
- **Criterios de aceptación concretos**: textos exactos de la UI, mensajes de error, ejemplos de entrada → salida. Se citan textualmente en la spec.
- **Partes independientes marcadas**: qué piezas se pueden construir en paralelo.
- **Sin código del plugin**: `plugin.toml` y `.luau` los escriben los programadores a partir de la spec.

## Plugins de barra

- **El panel sale pegado a la barra**, como parte de ella, nunca separado como una ventana flotante. En el `[[panel]]` del `plugin.toml`:
  ```toml
  placement = "attached"
  position = "auto"
  open_near_click = true
  dismiss_on_outside_click = true
  ```
  y el widget lo abre con la acción del shell, para que el panel se ancle al clic:
  ```toml
  [widget.actions]
  left = "panel-toggle <author>/<plugin>:<panel>"
  ```
  Referencia: `jrohland/claudecode` (panel `popout`).
- **El texto del widget va siempre en una sola línea**, en barra horizontal y vertical.
- **Tamaño configurable**: carátula/icono, texto y largo del widget se exponen como ajustes.
- **Ajustes del widget en `[[widget.setting]]`** (bajo `[[widget]]`), para que aparezcan en el diálogo del widget de la barra. `[[setting]]` en la raíz es solo para ajustes de todo el plugin (Ajustes → Plugins). Si existe un widget nativo equivalente, se copian sus claves y textos (ej.: `media` → `min_length`, `max_length`, `art_size`, `title_scroll`, `hide_when_no_media`, `hide_when_idle`).
- **Scroll**: "Habilitar scroll" (`enable_scroll`) lo maneja el shell; el plugin solo implementa `onScroll(axis, steps, startsGesture)`.

## Bases de los plugins

- **Referencia base**: [Desarrollo de plugins de Noctalia v5.7.0](https://docs.noctalia.dev/noctalia/v5.7.0/plugins/development/). Ambos agentes la leen antes de diseñar o implementar, y la siguen salvo que la spec diga otra cosa.
- Noctalia 5.7.0, Luau + `plugin.toml`. `plugin_api` es el nivel mínimo que requieran las capacidades que usa cada plugin (la API es acumulativa y Noctalia 5.7.0 soporta de 3 a 60); el diseño lo declara en su `architecture.md` y no se sube sin necesidad. Ejemplo: `media-player` usa `noctalia.mediaPlayer()` y `ui.fillLabel`, que exigen `plugin_api = 51`.
- Un directorio por plugin en la raíz del repo (p. ej. `translator-es-en/`).
- `~/.local/share/noctalia-plugins` es un symlink a este directorio.
- Validar: `noctalia plugins lint <path>`.
- Gestionar: `noctalia msg plugins list|enable|disable|source`.
