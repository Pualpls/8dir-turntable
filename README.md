# 8-Dir Turntable (para Aseprite 1.3+)

[Español](#español) | [English](#english)

---

## Español

Comparador de perspectivas en **8 direcciones**, **giro de pose por índice de frame (*turntable*)**, vista de animaciones en paralelo y exportación de **GIF con espejo horizontal automático** para **Aseprite 1.3+**.

### ¿Qué hace?
- Reconoce automáticamente tus Tags de dirección (`Down`, `Down-Right`, `Right`, `Up-Right`, `Up` y sus equivalentes en español/inglés `S`, `SE`, `E`, `NE`, `N`, `abajo`, `derecha`, `arriba`, etc.).
- **Espejo automático de 5 a 8 direcciones:** Si solo animas 5 perspectivas (`Down` hasta `Up`), genera automáticamente las 3 perspectivas izquierdas (`Down-Left`, `Left`, `Up-Left`) espejeadas en vivo para ver el giro completo de 360°.
- **Modo Pose / Turntable:** Gira un mismo cuadro de pose a través de las 8 direcciones para detectar errores de volumen, proporciones o silueta entre ángulos.
- **Modo Animaciones en paralelo:** Compara todas las perspectivas moviéndose sincronizadas al mismo tiempo.
- **Exportación directa a GIF** de la vista de giro o comparativa.

### Tutorial paso a paso (Cómo usarlo)
1. **Instalación:**
   - Descarga `8DirTurntable.lua`.
   - En Aseprite ve a `File > Scripts > Open Scripts Folder` y guarda el archivo ahí.
   - Ejecuta `File > Scripts > Rescan Scripts Folder`.
2. **Nombra tus Tags de dirección:**
   - Agrupa tus animaciones por acción (ej. Tag padre `Walk` con sub-tags `Up`, `Up Right`, `Right`, `Down Right`, `Down`) o usa los nombres de dirección directamente en tus Tags.
3. **Compara y gira tu personaje:**
   - Abre el script desde `File > Scripts > 8DirTurntable`.
   - Elige la animación en el selector superior, alterna entre vista de **giro de pose** y **animaciones paralelas**, y verifica que todas las perspectivas coincidan en altura, volumen y ritmo.
   - Cuando quieras compartir tu progreso o revisarlo fuera de Aseprite, usa la opción integrada para exportar el **GIF**.

## Otros scripts de esta colección (Aseprite 1.3+)

- **[paperdoll-browser](https://github.com/Pualpls/paperdoll-browser)** — Navegador jerárquico de prendas, cabello y capas con miniaturas en vivo para Aseprite 1.3+.
- **[tag-navigator](https://github.com/Pualpls/tag-navigator)** — Navegador en árbol de Tags anidados con despliegue inline y salto rápido de frames para Aseprite 1.3+.
- **[sheet-grid-editor](https://github.com/Pualpls/sheet-grid-editor)** — Editor en cuadrícula por Tags estilo Pyxel Edit, recorte visual X/Y con zoom, herramientas de dibujo/selección y playback en vivo para Aseprite 1.3+.

## Comunidad Latina de Pixel Art (Discord)

¿Haces pixel art, animaciones o videojuegos 2D? Únete a la **Comunidad Latina de Pixel Art** en Discord para compartir avances, pedir feedback, resolver dudas de Aseprite y conectar con otros artistas:

👉 **Únete aquí:** https://discord.gg/8zXN2X75T


## Actualizaciones (`v1.0.0`)

Para enterarte automáticamente cuando salga una nueva versión sin que el script ejecute comandos externos, haz clic en **`Watch` → `Custom` → marca `Releases`** en la parte superior de este repositorio.

## Autor y contacto

- **X (Twitter):** [@GoblinDl](https://x.com/GoblinDl)
- **Reportar errores o sugerencias:** Abre un Issue en este repositorio.


---

## English

**8-direction perspective comparator**, **frame-index pose turntable**, compact parallel animation viewer, and **auto-mirrored GIF exporter** for **Aseprite 1.3+**.

### Features
- Automatically detects directional Tags (`Down`, `Down-Right`, `Right`, `Up-Right`, `Up`, plus aliases like `S`, `SE`, `E`, `NE`, `N`, `front`, `abajo`, etc.).
- **5-to-8 direction auto-mirroring:** Draw only 5 base perspectives (`Down` through `Up`) and preview all 8 directions (`360°` turnaround) with automatic horizontal mirroring for `Down-Left`, `Left`, and `Up-Left`.
- **Pose / Turntable mode:** Spin a single pose frame index across all 8 angles to spot volume, height, or silhouette inconsistencies immediately.
- **Parallel animation mode:** Watch all directions animate side-by-side in sync.
- **Built-in GIF export** for sharing turnarounds and 8-dir previews.

### Quick Tutorial
1. **Install:**
   - Download `8DirTurntable.lua`.
   - In Aseprite, open `File > Scripts > Open Scripts Folder` and copy the file inside.
   - Run `File > Scripts > Rescan Scripts Folder`.
2. **Tag your perspectives:**
   - Nest directional Tags under an animation group Tag (e.g., `Walk` containing `Up`, `Up Right`, `Right`, `Down Right`, `Down`) or use standard directional Tag names directly.
3. **Preview & export:**
   - Run `File > Scripts > 8DirTurntable`.
   - Pick an animation from the dropdown, switch between **pose turntable** and **parallel views**, and export a turnaround **GIF** whenever you want to share your work.

## Related Aseprite Scripts

- **[paperdoll-browser](https://github.com/Pualpls/paperdoll-browser)** — Hierarchical outfit, hair & layer browser with live thumbnails and slot exclusivity for Aseprite 1.3+.
- **[tag-navigator](https://github.com/Pualpls/tag-navigator)** — Hierarchical tag tree navigator with inline expand, drill-down and quick frame jump for Aseprite 1.3+.
- **[sheet-grid-editor](https://github.com/Pualpls/sheet-grid-editor)** — Pyxel Edit-style cropped tag-grid editor, interactive visual X/Y cropper with zoom, drawing/selection tools & real-time playback for Aseprite 1.3+.

## Updates (`v1.0.0`)

To get notified automatically when a new version is released without the script running external commands, click **`Watch` → `Custom` → check `Releases`** at the top of this repository.

## Author & Contact

- **X (Twitter):** [@GoblinDl](https://x.com/GoblinDl)
- **Bug reports & feature requests:** Please open an Issue in this repository.

