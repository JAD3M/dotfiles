# Sistema de diseño — plugins de Noctalia

Reglas visuales compartidas por todos los plugins. El plugin real **no** hardcodea colores: usa solo roles de paleta de Noctalia. Los mockups HTML dibujan con hex aproximados de un tema morado oscuro porque un navegador no tiene la paleta; esos hex no van en el código.

## Colores (roles de paleta)

| Uso | Rol de Noctalia |
| --- | --- |
| Fondo de panel | `surface` |
| Chip, carátula vacía, separador | `surface_container` (`surface_variant` está retirado desde el nivel 43) |
| Acento (título, relleno del slider, botón activo) | `primary` |
| Acento alterno (anillo visualizador) | `secondary` |
| Texto sobre acento | `on_primary` |
| Texto principal | `on_surface` |
| Texto secundario | `on_surface_variant` |

## Adaptación al tema (obligatorio)

Los plugins siguen el tema del shell sin código extra si cumplen estas reglas:

1. **Siempre el nombre del rol** en las props de color (`color`, `fill`, `track`, `border`…): `"primary"`, `"on_surface"`, `"surface_variant"`. Noctalia los resuelve contra la paleta activa en vivo, así que cambian solos al cambiar el tema, entre oscuro y claro o al cambiar el fondo de pantalla.
2. **Transparencias con sufijo de alfa**: `"primary/0.6"` (el rol al 60 %). También se resuelve en vivo. No se calcula con hex.
3. **Nunca hex fijos** (`#dcb7ff`) ni valores leídos con `noctalia.getColor(role)`: `getColor` devuelve una foto del momento y no se actualiza al cambiar el tema. Solo es válido para un color deliberadamente fuera de la paleta.
4. **Pareja texto/fondo**: todo texto sobre un fondo de acento usa su rol `on_*` (`on_primary` sobre `primary`), para que el contraste se mantenga en temas claros y oscuros.
5. **Widget de barra**: `ui.label` y `ui.glyph` sin `color` heredan el color del widget; solo se fija `color` para el acento (`"primary"`).
6. Los mockups usan hex aproximados de un tema morado oscuro solo para dibujar; no son valores del plugin.

Roles usados por `media-player` (existen en la paleta de 28 roles): `surface`, `surface_container`, `primary`, `on_primary`, `on_surface`, `on_surface_variant`.

## Tipografía

- Se hereda la fuente del shell (monoespaciada en el tema actual). No se declara `fontFamily`.
- Título de pista: `fontSize` 18, `fontWeight = "bold"`, color `primary`.
- Artista: 14, `on_surface`. Álbum: 12, `on_surface_variant`.
- Tiempos: 12, `on_surface_variant`.

## Espaciado y forma

- Padding de panel: 20 px. Separación entre bloques: 16 px. Separación dentro de un bloque: 8 px.
- Radio de tarjeta: 16 px. Botones y carátula: según radio del shell.
- Botón principal (play/pausa): 48 px, variante `primary`. Secundarios: `ghost`, 36 px.

## Idioma de la UI

Textos en español (idioma del shell). Todo texto visible va en `translations/es.json` con clave; los textos exactos de cada plugin están en su `architecture.md`.
