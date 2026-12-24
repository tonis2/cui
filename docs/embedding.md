# Embedding CUI in Vulkan Engines & 3D Games

CUI separates UI logic from Vulkan hosting so you can adopt only the layer you
need:

| Mode | When to use | Entry point |
| --- | --- | --- |
| Standalone host | Desktop tools, editors, demos | `cui::vulkan::Renderer` |
| Shared window with 3D scene | Prototypes or `three.c3` apps letting CUI own the window/swapchain | `Renderer.scene` (`SceneRecorder`) |
| Custom engine host | Existing Vulkan device, swapchain, frame loop, or game engine | `cui::vulkan::CanvasPass` |

For general UI patterns, theming, and best practices, see [guide.md](guide.md).

---

## 1. Standalone Host (`Renderer`)

`cui::vulkan::new` opens a window, creates the Vulkan device/swapchain, and
wraps a `CanvasPass`:

```c3
import cui;
import cui::vulkan;

Renderer renderer = vulkan::new(
	window_size: { 1280, 720 },
	loop_mode: LoopMode.ON_DEMAND, // sleeps at ~0% CPU when idle
	clear_color: { 0.11, 0.12, 0.15, 1.0 },
	quit_on_escape: false, // let Dialog / KeybindButton / game handle Esc
	title: "My App",
)!!;
defer catch renderer.free();

Ui* ui = cui::new_ui(renderer.window_size);
defer ui.free();

while (renderer.frame(ui)!!)
{
	// App logic runs after input dispatch and frame presentation.
}
```

- Use `LoopMode.ON_DEMAND` for desktop apps and editors; animations (`Spring`,
  `Tween`, `Animated`), `ToastStack`, and `RichText` typewriter automatically
  wake the loop while active and let it sleep when settled.
- Use `LoopMode.CONTINUOUS` when rendering an always-animating 3D scene.

---

## 2. Drawing a 3D Scene Under CUI (`Renderer.scene`)

Set `renderer.scene` and `renderer.scene_ctx` to record your own Vulkan draws
inside CUI's render pass before the UI composites on top:

```c3
fn void? record_world(void* ctx, CommandBuffer cmd, Extent2D extent)
{
	Game* game = (Game*)ctx;
	// Update camera here (runs right after process_input, avoiding 1-frame lag).
	game.update_camera(extent);
	game.render_scene(cmd, extent)!;
}

renderer.scene = &record_world;
renderer.scene_ctx = &game;
```

Key details:
- CUI binds and clears a depth attachment every frame (`renderer.depth_format`),
  while CUI's own pipeline keeps `enable_depth = false`. Build your 3D pipeline
  against `renderer.device`, `renderer.allocator`, `renderer.graphics_queue`,
  `renderer.depth_format`, and `renderer.extent` with `enable_depth = true`.
- Viewport and scissor are set before `scene` and restored after; CUI re-binds
  its own pipeline, descriptors, and push constants unconditionally.

---

## 3. Engine-Owned Vulkan Loop (`CanvasPass`)

`CanvasPass` owns only what draws a `Canvas`: one graphics pipeline, device-address
buffers (`CANVAS_SLOTS` copies), uniform buffer, and descriptor sampler array.
No window, swapchain, or frame loop.

### Initialization

```c3
import cui;
import cui::vulkan;

// Allocator must support MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT.
// Pass vk::FORMAT_UNDEFINED for depth_format if your pass has no depth attachment.
CanvasPass pass = vulkan::new_canvas_pass(
	device: engine.device,
	allocator: &engine.allocator,
	queue: engine.graphics_queue,
	color_format: engine.color_format,
	depth_format: engine.depth_format,
	window_size: logical_size,
)!!;
defer pass.free();
```

### Per-frame synchronization contract (`CANVAS_SLOTS`)

`CanvasPass` double-buffers its host-visible GPU buffers across `CANVAS_SLOTS`
(currently `2`) slots. To avoid overwriting a buffer the GPU is still reading:

1. **Wait for the fence `CANVAS_SLOTS` submissions back.**
2. Build an `InputFrame` in logical pixels and call `ui.process_input(frame, dt)`.
3. **Outside any render pass**, call `pass.upload(ui, logical_size)!` exactly
   once per submitted frame. This flushes the `Ui`, syncs the glyph atlas, grows
   buffers if needed, rebuilds the pipeline if texture count changed, and uploads
   only dirty lists into the current slot.
4. **Inside your render pass**, call `pass.record(cmd, extent)!`. This emits a
   single instanced draw over the UI.

```c3
// Frame loop sketch:
wait_for_fence(frame_fences[frame_idx]);

ui.pixel_ratio = engine.backing_scale();
ui.process_input(input_frame, dt);

// Outside render pass:
pass.upload(ui, logical_size)!;

begin_render_pass(cmd, framebuffer, extent);
engine.record_3d(cmd, extent)!;
// Inside render pass, on top of the 3D scene:
pass.record(cmd, extent)!;
end_render_pass(cmd);
```

> If your engine keeps more than `CANVAS_SLOTS` frames in flight simultaneously,
> raise `CANVAS_SLOTS` in `src/vulkan/canvas_pass.c3` to match.

### Textures & Resize

- `pass.load_image(path)` loads an image file and returns a `cui::Texture`.
- `pass.load_pixels(rgba, width, height, linear: false)` uploads raw RGBA bytes.
- `pass.update_pixels(tex, rgba, width, height, linear: false)` re-uploads in
  place when dimensions match (useful for live previews or render targets).
- On window resize, call `ui.resize(new_logical_size)` and pass
  `new_logical_size` to `pass.upload(...)`.
- The SDF glyph/icon atlas syncs automatically during `pass.upload`.

### Input, Gamepad & Clipboard

- `InputFrame.mouse` is in **logical pixels** (top-left origin), matching
  `logical_size` passed to `new_ui` / `resize`.
- `InputFrame.keys_down` uses X11 keycodes matching `cui::Key` (translate from
  your platform layer if it uses a different key space).
- `InputFrame.nav` accepts `NavAction` (`UP`, `DOWN`, `LEFT`, `RIGHT`, `ACCEPT`,
  `CANCEL`, `NEXT`, `PREV`) for gamepad D-pad / face-button navigation.
- Set `InputFrame.scroll_precise = true` for trackpad pixel-smooth scrolling so
  `wheel_zoom_factor` scales gently instead of treating deltas as wheel notches.
- Provide a system clipboard with `ui.provide(&clipboard)` implementing
  `ClipboardRead` and `ClipboardWrite` (without one, copies stay in-process).

---

## 4. Game UI & `three.c3` Patterns

### Input separation (HUD vs 3D camera/controls)

Do not forward clicks/drags or consumed keys to the 3D game when the UI handled them:

```c3
bool ui_wants_mouse = ui.hovered != null || ui.captured != null || ui.is_dragging();
if (!ui_wants_mouse)
{
	game.orbit_camera(input_frame);
}

if (!ui.key_taken(Key.SPACE))
{
	game.jump();
}
```

> Make sure your root `OverlayItem` for the HUD leaves `blocks_pointer = false`
> and decorative containers (`WorldAnchor`, `ToastStack`, `RichText`, `Label`)
> keep `ignores_pointer = true` — otherwise `ui.hovered` is always non-null.

### Layered HUD

```c3
@canvas(ui)
{
	@tree((OverlayStack) { })
	{
		@tree((OverlayItem) { .layer = OverlayLayer.HUD })
		{
			// health bars, minimap, WorldAnchor markers
		};
		@tree((OverlayItem) { .layer = OverlayLayer.WINDOW })
		{
			// draggable inventory / inspector windows
		};
		@tree((OverlayItem) { .layer = OverlayLayer.MODAL, .blocks_pointer = true })
		{
			// pause / confirm modal (mount only while open or wrap Dialog)
		};
		@tree((OverlayItem) { .layer = OverlayLayer.TOAST })
		{
			@node((ToastStack) { .corner = ToastCorner.TOP_RIGHT }).with_id("toasts");
		};
	};
};
```

### 3D-to-2D World Markers (`WorldCamera` & `WorldAnchor`)

Provide a shared `WorldCamera` once, update it each frame, and call
`ui.invalidate(WorldCamera)`:

```c3
WorldCamera hud_cam = { .view_proj = proj * view, .ndc_y_down = false };
ui.provide(&hud_cam);

// Inside HUD tree:
@tree((WorldAnchor) {
	.world_pos = enemy.head_pos,
	.align_x = MarkerAlign.CENTER,
	.align_y = MarkerAlign.END,
	.screen_offset = { 0, -6 },
	.clamp_to_edge = true,
	.edge_margin = 24,
})
{
	@node((ProgressBar) { .size = { 64, 8 }, .value = enemy.hp_ratio, .ghost = enemy.ghost_hp });
};

// Each frame when camera moves:
hud_cam.view_proj = proj * view;
ui.invalidate(WorldCamera);
```

- Set `ndc_y_down = true` when using a Y-flipped Vulkan projection matrix; leave
  `false` for OpenGL-style Y-up projections.
- Behind-camera points set `anchor.projected.in_front == false` and clamp to the
  correct screen edge without negative-`w` inversion.
- Use `anchor.projected.angle` (radians from viewport center) to rotate an
  off-screen waypoint arrow.
- With `clamp_to_edge = false`, markers behind the camera hide automatically
  (and setting `hide_off_screen = true` hides off-edge front markers too).

### Recommended Game UI Building Blocks

- **HUD readouts**: `WatchLabel` watching game state (zero polling).
- **Health / stamina / mana**: `ProgressBar` with `ghost` trailing damage bar
  and optional `segments`, or `RadialGauge` for cooldowns.
- **Dialogue & tooltips**: `RichText` with inline color/icon spans and
  `start_typewriter` / `reveal_all` (layout bounds never jump while revealing).
- **Controls menu**: `KeybindButton` with `format_chord` and `chord`/`clearable`.
- **Notifications**: `ToastStack` with `ToastKind` accents, hover pause, and
  sticky option.
- **Inspector / debug panels**: `DragFloat`, `VecField`, `ColorPicker`,
  `SplitPane`, `Tabs`, `Tree`, `VirtualList`, `Table`, and `CurvePlot`.
