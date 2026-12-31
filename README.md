# 8-Dir Turntable (para Aseprite 1.3+)

[Español](#español) | [English](#english)

---

## Español

Comparador de perspectivas en **8 direcciones**, **giro de pose por índice de frame (*turntable*)**, vista de animaciones en paralelo y exportación de **GIF con espejo horizontal automático** para **Aseprite 1.3+**.

### ¿Qué hace?
- Reconoce automáticamente tus Tags de dirección (`Down`, `Down-Right`, `Right`, `Up-Right`, `Up` y sus equivalentes en español/inglés `S`, `SE`, `E`, `NE`, `N`, `abajo`, `derecha`, `arriba`, etc.).
- **Espejo automático de 3 a 4 y de 5 a 8 direcciones:** El control `Completar en espejo` genera las direcciones laterales y diagonales faltantes a partir de sus opuestas y conserva las perspectivas dibujadas.
- **Giro de pose:** Recorre las perspectivas de un mismo frame relativo, manteniendo las dimensiones y el centro del lienzo original. El índice se selecciona con las flechas de la vista o cambiando de frame en la línea de tiempo. Al desactivar los espejos puedes activar `Ping-pong` para recorrer las direcciones en ambos sentidos.
- **Animación paralela:** Distribuye los personajes alrededor de un anillo compacto y reproduce cada perspectiva con las duraciones reales de sus frames.
- **Cuadrícula de píxeles:** Activa `Px` o pulsa `|` con el foco en la vista previa. A partir de 2x, cada celda representa un píxel original y cada octava línea se marca con más intensidad. Esta guía es exclusiva de la vista previa.
- **Piel de cebolla en la vista previa:** Pulsa `Onion` para activarla o apagarla. La flecha permite elegir **Anterior** (rojo), **Siguiente** (azul) o ambos, y ajustar la opacidad del 5 al 95 %. En Giro puedes activar **Perspectivas (mismo frame)** para ver la dirección anterior en lila y la siguiente en amarillo. Al desactivarlo vuelves a los frames vecinos de la misma dirección. En Paralela cada perspectiva sigue su propia secuencia. Las guías aparecen sobre el reflejo y detrás del personaje. Respetan sus píxeles semitransparentes y se excluyen de las exportaciones.
- **Todas y Centro fijo:** `Todas` recorre los grupos de animación en orden. En la vista paralela mantiene las posiciones de las perspectivas entre grupos, y en el giro conserva el índice de pose seleccionado. `Centro fijo` conserva la alineación original también al cambiar manualmente de animación en paralelo.
- **Zoom y ventana adaptables:** La primera vez se aprovecha el alto disponible de Aseprite. Al volver a abrir, se recuperan el tamaño y la posición relativos al editor, incluso en otro monitor con ventanas múltiples activadas. El zoom se ajusta al mayor valor entero que quepa. La rueda del ratón o `+` / `−` controlan el zoom, arrastrar desplaza la vista ampliada y pulsar el valor de zoom restablece el ajuste automático.
- **Exportación directa a GIF:** El giro exporta las perspectivas de la pose elegida en el lienzo original; la vista paralela exporta el ciclo de animación. Puedes configurar la escala y usar un fondo de color o transparente.

### Tutorial paso a paso (Cómo usarlo)
1. **Instalación:**
   - Descarga `8DirTurntable.lua`.
   - En Aseprite ve a `File > Scripts > Open Scripts Folder` y guarda el archivo ahí.
   - Ejecuta `File > Scripts > Rescan Scripts Folder`.
2. **Nombra tus Tags de dirección:**
   - Crea un Tag padre por acción (ej. `Walk`) y sub-tags dentro de su rango para cada dirección (`Up`, `Up Right`, `Right`, `Down Right`, `Down`).
3. **Compara y gira tu personaje:**
   - Abre el script desde `File > Scripts > 8DirTurntable`.
   - Elige la animación en el selector superior. En **Giro de pose**, selecciona el frame relativo con `<` / `>` (o `←` / `→`) o desde la línea de tiempo. Usa `P<` / `P>` (o `↑` / `↓`) para cambiar de perspectiva en el mismo frame sin detener el Play. Pulsa `Pausa` para detener el giro.
   - Cambia a **Animación paralela** para revisar el movimiento de todas las direcciones. Selecciona `Todas` para reproducir los grupos consecutivamente o activa `Centro fijo` para mantener el registro entre animaciones.
   - Ajusta el zoom con la rueda o con `+` / `−`, y pulsa el valor de zoom para volver al encaje automático.
   - Pulsa **`Exportar GIF`** y elige el archivo de destino y su escala.

## Otros scripts de esta colección (Aseprite 1.3+)

- **[paperdoll-browser](https://github.com/Pualpls/paperdoll-browser)** — Navegador jerárquico de prendas, cabello y capas con miniaturas en vivo para Aseprite 1.3+.
- **[tag-navigator](https://github.com/Pualpls/tag-navigator)** — Navegador en árbol de Tags anidados con despliegue inline y salto rápido de frames para Aseprite 1.3+.
- **[sheet-grid-editor](https://github.com/Pualpls/sheet-grid-editor)** — Editor en cuadrícula por Tags estilo Pyxel Edit, recorte visual X/Y con zoom, herramientas de dibujo/selección y playback en vivo para Aseprite 1.3+.
- **[color-ramps](https://github.com/Pualpls/color-ramps)** — Generador unificado de rampas de color (`Shade`, `Light`, `Sat`, `Hue`, `Puente OKLab`) + Mapa de Paleta conectado e interactivo para Aseprite 1.3+.

## Comunidad Latina de Pixel Art (Discord)

¿Haces pixel art, animaciones o videojuegos 2D? Únete a la **Comunidad Latina de Pixel Art** en Discord para compartir avances, pedir feedback, resolver dudas de Aseprite y conectar con otros artistas:

👉 **Únete aquí:** https://discord.gg/8zXN2X75T


## Actualizaciones (`v1.4.3`)

Novedades: soporte para **subetiquetas internas** dentro de cada perspectiva (respeta su dirección y `Repetir` sin entrar en conflicto con las perspectivas); eliminada la barra de estado inferior para dar más alto a la vista previa; además de `Ping-pong` paralelo, clic directo en modo `Giro`, interfaz compacta plegable (`Opciones`), selector con color de etiqueta, sliders con caja numérica (`Velocidad`, `Separación`, `Redondez`, `Margen`), `Reflejo` con opacidad (5–95%), orden de profundidad (`Down` al frente), repeticiones configurables en `Todas` y zoom `1.5x`.


Para enterarte automáticamente cuando salga una nueva versión sin que el script ejecute comandos externos, haz clic en **`Watch` → `Custom` → marca `Releases`** en la parte superior de este repositorio.

## Autor y contacto

- **Portafolio:** [GoblinDl Portfolio](https://pualpls.github.io/goblind/)
- **X (Twitter):** [@GoblinDl](https://x.com/GoblinDl)
- **Reportar errores o sugerencias:** Abre un Issue en este repositorio.


---

## English

**8-direction perspective comparator**, **frame-index pose turntable**, compact parallel animation viewer, and **auto-mirrored GIF exporter** for **Aseprite 1.3+**.

### Features
- Automatically detects directional Tags (`Down`, `Down-Right`, `Right`, `Up-Right`, `Up`, plus aliases like `S`, `SE`, `E`, `NE`, `N`, `front`, `abajo`, etc.).
- **3-to-4 and 5-to-8 direction auto-mirroring:** Use `Completar en espejo` (Complete with mirrors) to generate missing side and diagonal views from their opposites while preserving hand-drawn perspectives.
- **Pose turntable:** Rotate a single relative frame through the available directions while preserving the original canvas dimensions and center. Select the relative frame with the preview arrows or from the timeline. Disable mirroring to enable `Ping-pong` and rotate back and forth.
- **Parallel animation:** Arranges all directions around a compact ring and plays each perspective using its original frame durations.
- **Pixel grid:** Click `Px` or press `|` while the preview has focus. At 2x and above, each cell represents one source pixel and every eighth line is stronger. The grid is a preview-only guide.
- **Preview onion skin:** Click `Onion` to toggle the guides. Use its arrow to select **Previous** (red), **Next** (blue), or both, and adjust opacity from 5 to 95%. In Spin, enable **Directions (same frame)** to see the previous direction in lilac and the next in yellow. Disable it to compare neighboring frames in the current direction. Parallel uses each direction’s own sequence. Guides appear above reflections and behind characters, preserve semitransparent character pixels and are excluded from exports.
- **All animations and fixed center:** `Todas` (All) runs through the animation groups in order. The parallel view keeps each perspective in the same location across groups, and the turntable keeps the selected relative pose. `Centro fijo` (Fixed center) also preserves registration when manually switching animations in parallel.
- **Adaptable zoom and window:** The first launch uses the available Aseprite window height. Subsequent launches restore the size and position relative to the editor, including on another monitor with multiple windows enabled. The artwork fits at the largest whole-number zoom available. Scroll the mouse wheel or use `+` / `−` to zoom, drag to pan an enlarged view, and click the zoom value to reset to auto-fit.
- **Built-in GIF export:** The turntable exports the selected pose at the original canvas dimensions; the parallel view exports the animation cycle. Choose an output scale and a solid or transparent background.

### Quick Tutorial
1. **Install:**
   - Download `8DirTurntable.lua`.
   - In Aseprite, open `File > Scripts > Open Scripts Folder` and copy the file inside.
   - Run `File > Scripts > Rescan Scripts Folder`.
2. **Tag your perspectives:**
   - Create a parent Tag for each animation (e.g., `Walk`) and nest directional Tags within its range (`Up`, `Up Right`, `Right`, `Down Right`, `Down`).
3. **Preview & export:**
   - Run `File > Scripts > 8DirTurntable`.
   - Pick an animation from the dropdown. In **Giro de pose** (Pose turntable), select a relative frame with `<` / `>` (or `←` / `→`) or from the timeline. Use `P<` / `P>` (or `↑` / `↓`) to switch perspective on the same frame without stopping playback. Click `Pausa` (Pause) to stop the turntable.
   - Switch to **Animación paralela** (Parallel animation) to review motion in all directions. Choose `Todas` (All) to play each animation group in sequence, or enable `Centro fijo` (Fixed center) to preserve the registration across animations.
   - Use the mouse wheel or `+` / `−` to zoom, and click the zoom value to restore auto-fit.
   - Click **`Exportar GIF`** (Export GIF), choose an output file and its scale.

## Related Aseprite Scripts

- **[paperdoll-browser](https://github.com/Pualpls/paperdoll-browser)** — Hierarchical outfit, hair & layer browser with live thumbnails and slot exclusivity for Aseprite 1.3+.
- **[tag-navigator](https://github.com/Pualpls/tag-navigator)** — Hierarchical tag tree navigator with inline expand, drill-down and quick frame jump for Aseprite 1.3+.
- **[sheet-grid-editor](https://github.com/Pualpls/sheet-grid-editor)** — Pyxel Edit-style cropped tag-grid editor, interactive visual X/Y cropper with zoom, drawing/selection tools & real-time playback for Aseprite 1.3+.
- **[color-ramps](https://github.com/Pualpls/color-ramps)** — Unified pixel-art color ramp generator (`Shade`, `Light`, `Sat`, `Hue`, `OKLab Bridge`) + interactive connected Palette Map for Aseprite 1.3+.

## Updates (`v1.4.3`)

What's new: support for **nested inner sub-tags** inside each perspective (honors their direction and `Repeats` without conflicting with perspective detection); removed the bottom status bar for more vertical preview space; plus parallel `Ping-pong`, click-to-jump in `Giro` mode, collapsible compact UI (`Opciones`), tag-colored picker, inline numeric sliders (`Speed`, `Spacing`, `Roundness`, `Margin`), ground `Reflection` with opacity (5–95%), camera depth sorting (`Down` in front), configurable repeats in `Todas`, and `1.5x` zoom.


To get notified automatically when a new version is released without the script running external commands, click **`Watch` → `Custom` → check `Releases`** at the top of this repository.

## Author & Contact

- **Portfolio:** [GoblinDl Portfolio](https://pualpls.github.io/goblind/)
- **X (Twitter):** [@GoblinDl](https://x.com/GoblinDl)
- **Bug reports & feature requests:** Please open an Issue in this repository.

