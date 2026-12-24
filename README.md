# CUI

GPU-rendered retained-mode UI library for C3, built for desktop apps and game UIs.

Every drawing is an SDF primitive — rounded rects, gradients, ellipses, lines,
arcs, shadows, textured quads, SVG icons, and SDF glyphs — and the entire canvas
renders in a **single instanced draw call**.

- **Declarative trees & flex** — `@canvas` / `@tree` / `@node` builder macros,
  `Row`/`Column` with 2-pass `Expanded`/`Spacer` flex, `SplitPane`, `Tabs`,
  `OverlayStack`, `Scroll` (2D + draggable thumbs), and `AreaHost` dock panes.
- **Composite & reactive widgets** — widgets can `build()` subtrees, `watch()`
  provided state (including `Theme` and `WorldCamera`), and re-run only when
  invalidated.
- **Rich single-draw rendering** — linear/radial gradients, 9-slice panels,
  texture tinting & UV sub-rects, SDF text outline/drop shadow, font fallback
  chains, per-fragment rounded clipping, and embedded SVG icons.
- **Complete input stack** — hit testing with bubbling, pointer capture,
  `Tab`/spatial/gamepad `NavAction` focus traversal & `focus_trap`,
  global/scoped `Shortcut` bindings, drag-and-drop with floating ghost, and
  cursor shapes.
- **Transforms & motion** — `set_transform` / `set_content_transform` move a
  subtree with one matrix write (hit tests, clips, and AA follow), plus
  `Spring`, `Tween`, `Animated`, and `LoopMode.ON_DEMAND` idle sleep.
- **Desktop & game UI widgets** — `DragFloat`, `VecField`, `ColorPicker`,
  `KeybindButton`, `ProgressBar`/`RadialGauge`, `RichText` (with typewriter
  reveal), `WorldAnchor` (3D-to-2D pinning), `ToastStack`, `VirtualList`,
  `Table`, `WatchLabel`, `Tree`, `TextField`, `MenuBar`, `ContextMenu`,
  `Dialog`, `CurvePlot`, `FileBrowser`, and `NodeGraph`.

## Documentation

- **[docs/guide.md](docs/guide.md)** — Mental model, ownership & lifetime rules,
  layout/flex, theming, input/focus/shortcuts/DnD, custom widgets, testing, and
  best practices (human + AI agent reference).
- **[docs/api.md](docs/api.md)** — Concise API reference across `cui`,
  `cui::widgets`, `cui::icons`, `cui::camera`, and `cui::vulkan`.
- **[docs/embedding.md](docs/embedding.md)** — Embedding CUI in Vulkan engines
  and 3D games (e.g. `three.c3`) using `Renderer.scene` or `CanvasPass`.

## Install

CUI is its own sources and nothing else. It **vendors no dependencies**: the
windowing, image, font and Vulkan libraries are separate projects, and you
install them yourself next to `cui.c3l`. That keeps an engine that already uses
`c3w` or `image` from compiling a second, colliding copy of them.

Run this in **your own project**, not in a clone of cui:

```sh
mkdir -p lib

# cui itself
curl -fsSL -o lib/cui.c3l \
  https://github.com/tonis2/cui/releases/latest/download/cui.c3l

# vk carries prebuilt macOS loader + driver dylibs, so download it from releases.
curl -fsSL -o lib/vulkan.c3l \
  https://github.com/tonis2/Vulkan.c3/releases/download/latest/vulkan.c3l
```

Add `cui` and its peer dependencies in `project.json`:

```json
{
  "dependency-search-paths": [ "lib" ],
  "dependencies": [ "cui", "vk", "c3w", "image", "font" ],
  "targets": {
    "app": { "type": "executable" }
  }
}
```

## Quick Start

```c3
import cui;
import cui::widgets;
import cui::vulkan;

fn void reset_clicked(Ui* ui)
{
	ui.@modify_id("progress", ProgressBar; bar) { bar.value = 0.0f; };
}

fn void main()
{
	Vec2 window_size = { 800, 500 };
	Renderer renderer = vulkan::new(window_size: window_size, loop_mode: LoopMode.ON_DEMAND)!!;
	defer catch renderer.free();

	Ui* ui = cui::new_ui(window_size);
	defer ui.free();
	ui.load_font("DejaVuSans.ttf")!!;

	Theme theme = widgets::DARK_THEME;
	ui.provide(&theme);

	@canvas(ui)
	{
		@tree((Padding) { .insets = widgets::insets_all(16) })
		{
			@tree((Column) { .gap = 10, .size = { 320, 0 } })
			{
				@node((Label) { .text = "Hello, CUI", .size = 20 });
				@node((ProgressBar) { .value = 0.65f, .label = "65%" }).with_id("progress");
				@node((Button) { .label = "Reset", .on_click = &reset_clicked });
			};
		};
	};

	while (renderer.frame(ui)!!)
	{
		// per-frame app or game logic
	}
}
```

- Pass a widget by **value** (struct literal) and the element heap-copies and
  owns it; pass a **pointer** to keep ownership in app state.
- Strings and slices given to widgets are **borrowed** (exceptions are noted in
  [docs/guide.md](docs/guide.md#3-ownership--memory-rules)).
- Callbacks receive `Ui*` so they can query or mutate any element with
  `ui.@modify`, `ui.@modify_id`, `ui.find_id`, or `ui.invalidate(MyState)`.

## Modules

| Module | What it is |
| --- | --- |
| `cui` | Core retained tree, `Widget` interface, `Painter`, `TextSystem`, input, focus/nav, shortcuts, drag-and-drop, motion, gestures, headless driving, and GPU contract. No Vulkan or windowing dependency. |
| `cui::widgets` | Built-in layout, form, inspector, overlay, text, world-anchor, virtualized data, menu, dialog, docking, and node-graph widgets plus `Theme`. |
| `cui::icons` | Embedded SVG icon constants (`CHECK`, `CHEVRON_*`, `CLOSE`, `TREE_*`). |
| `cui::camera` | Pure-math projection/view helpers producing the matrices the shader expects. |
| `cui::vulkan` | `CanvasPass` (draws a `Canvas` into your command buffer) and `Renderer` (standalone window + swapchain + input host). See [docs/embedding.md](docs/embedding.md). |

```
src/core/      ui.c3, input.c3, shortcut.c3, dnd.c3, motion.c3, media.c3,
               transform.c3, clipboard.c3, path.c3, gesture.c3, drive.c3
src/render/    canvas.c3, text.c3, icon.c3, svg.c3, builtin_icons.c3,
               camera.c3, shader.c3
src/widgets/   basic.c3, theme.c3, describe.c3, tabs.c3, split_pane.c3,
               progress_bar.c3, drag_float.c3, vec_field.c3, color_picker.c3,
               keybind_button.c3, overlay.c3, rich_text.c3, world_anchor.c3,
               virtual_list.c3, table.c3, slider.c3, text_field.c3,
               segmented.c3, disclosure.c3, icon.c3, icon_strip.c3, steps.c3,
               grid.c3, wrap.c3, tree.c3, file_browser.c3, curve_plot.c3,
               menu.c3, context_menu.c3, tooltip.c3, dialog.c3, question.c3,
               confirm_dialog.c3, choice_dialog.c3, area.c3, node_graph.c3
src/vulkan/    canvas_pass.c3, renderer.c3, render_state.c3, vendored.c3
src/shaders/   shader.shady and compiled shader.spv
```

## Working on cui itself

`window`, `image`, `font`, and `shady` live in `lib/` as `.c3l` snapshots for
building CUI's own examples and tests (they are excluded from releases). `vk`
is downloaded into `lib/vulkan.c3l` using the command under [Install](#install).

```sh
c3c run ui                                      # transformed textured cards
c3c run layout                                  # Column/Row/Padding + custom Dial
c3c run composite                               # composite widgets
c3c run scroll                                  # clipping and scrolling
c3c run text                                    # SDF text rendering
c3c run nodes                                   # node graph editor
c3c test unittest --test-noleak --test-quiet    # fast headless unit tests
c3c test unittest --test-quiet                  # full suite with leak checks
```

The shader is written in [shady](https://github.com/tonis2/shady.c3) and
compiled in-process with `c3c run shaders` (`tools/compile_shaders.c3`), which
updates `src/shaders/shader.spv`. Commit both files after editing
`src/shaders/shader.shady`.
