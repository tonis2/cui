# CUI Guide & Best Practices

Developer and AI-agent reference for writing idiomatic, bug-free CUI apps in **C3 0.8.x**.
For concise symbol signatures see [api.md](api.md); for Vulkan / `three.c3` game
integration see [embedding.md](embedding.md).

---

## 1. Mental Model & Frame Lifecycle

CUI is a **retained-mode** element tree with **explicit invalidation**. Nothing
is diffed automatically. Each frame runs in three phases:

1. `ui.process_input(frame, dt)` — updates `ui.input`, hit-tests, delivers
   hover/mouse/drag/key/nav/shortcut callbacks, calls `update(dt)` hooks, and
   resolves `ui.cursor`.
2. App logic & callbacks mutate widget fields or provided state and call an
   invalidation method (`request_paint`, `request_layout`, `request_build`, or
   `ui.invalidate(T)`).
3. `ui.flush()` — executes pending **build** → **layout** → **paint + emit**
   passes into `ui.canvas` (one flat list of `Drawing`s, a transform palette,
   and a clip table).

### Per-frame cost by change type

| Operation | What runs on `flush()` |
| --- | --- |
| Nothing invalidated | Returns immediately; GPU redraws retained canvas |
| `elem.set_transform(m)` / `set_content_transform(m)` | One matrix write + palette upload (no layout, no paint) |
| `elem.set_opacity(a)` / `set_offset(p)` / `set_hidden(h)` | Re-emits cached drawings without re-running `paint()` |
| `elem.request_paint()` | Re-runs that element's `paint()` only (routes to `request_build()` on build-only composites) |
| `elem.request_layout()` | Re-layouts dirty spine; constraint cache prunes clean subtrees |
| `elem.request_build()` | Releases old built subtree, re-runs `build()`, then layout + paint |
| `ui.invalidate(T)` | One tree walk; invalidates every element watching `T` in the phase it read `T` |
| `ui.resize(size)` | Full tree relayout + re-emit |

---

## 2. Building Trees & Declarative Macros

Four `@builtin` macros build trees without threading `ui` through every line:

- `@canvas(ui) { ... };` — opens a build scope and installs its single root node via `ui.build(...)`.
- `@subtree(ui) { ... }` — returns the detached root `Element*` (used inside `Widget.build`).
- `@tree(widget) { ... };` — attaches a container and pushes it as the active scope for its body.
- `@node(widget, ...)` — attaches a leaf (optional extra args are child **widget values/pointers**, never `Element*`).

Outside `@canvas`/`@subtree`, use `ui.@node(widget, child_elems...)` (varargs here are `Element*`), `ui.mount(&widget, parent)`, `elem.append(child)`, and `ui.unmount(elem)`.

```c3
@canvas(ui)
{
	@tree((Column) { .gap = 8, .size = { 360, 0 } })
	{
		@node((Label) { .text = "Inspector", .size = 18 });
		@node((Row) { .gap = 6 },
			(Button) { .label = "Apply", .on_click = &apply_cb },
			(Button) { .label = "Reset", .on_click = &reset_cb });
	};
};
```

> **Note:** Inside `@subtree` / `@canvas`, `return` exits the enclosing function, and `@node(...)` extra args are **widgets** (whereas `ui.@node(...)` extra args are **`Element*`**).

---

## 3. Ownership & Memory Rules

1. **Widget struct ownership**
   - Pass by value (`(Button) { ... }`): CUI heap-copies the struct and frees it on release.
   - Pass by pointer (`&my_button`): caller owns the struct and must keep it alive until unmounted.
2. **Borrowed strings & slices (default)**
   - Nearly all widget strings and slices (`Label.text`, `Button.label`, `Tabs.labels`, `MenuBar.menus`, `Tree.rows`, `Table.columns`, `RichText.spans`, `Element.with_id`, `DragPayload.kind`/`label`) are **borrowed**.
   - **C3 trap:** A local `const` array lives on the current stack frame; slicing it into a widget creates a dangling pointer. Use module-level globals (`MenuItem[*] FILE_ITEMS = { ... };`), string literals, or element-scoped helpers below.
3. **Element-scoped & owned string exceptions**
   - Inside `build()` (or any element-owned helper), use `elem.fmt(fmt, ...)`, `elem.keep_str(s)`, and `elem.keep_slice(slice)` — allocations are tracked on `elem.build_allocs`, cleared automatically before each rebuild (after releasing old children), and freed on `unmount`. Call `elem.clear_owned()` only when refreshing imperatively outside `build()`.
   - `ToastStack.push` copies `title` and `message` onto `mem` — passing `string::tformat(...)` inside `@pool()` is safe.
   - `LiveLabel.text_of` and `WatchLabel.text_of` must return a `mem`-allocated `String` (the widget owns and frees it when `len > 0`). Returning the literal `""` is allowed and never freed.
   - `Table.cell_text` is called inside `@pool()` during `paint()`, so returning `string::tformat(...)` is safe and avoids heap churn.
4. **Containers inside widgets**
   - A zeroed `List`, `HashMap`, or `DString` silently allocates from **`tmem`** on its first push and corrupts after the enclosing `@pool()` closes.
   - Always initialize long-lived container fields with `mem` (e.g. `if (!self.items.allocator) self.items.init(mem, 0);`) and call `.free()` in `unmount`.
5. **Payloads & borrowed subtrees**
   - `elem.with_data(&state)` and `ui.provide(&state)` store borrowed `any` pointers; the target must outlive the element / `Ui`.
   - `elem.with_value(val)` heap-copies a value struct onto `elem.user_data` (survives composite rebuilds; freed on release or overwrite).
   - `widgets::borrow_content(ui, elem)` attaches a caller-owned `Element*` so releasing the host detaches it instead of freeing it (used by `Dialog.content` and composite `slots`).

---

## 4. Layout, Constraints, Flex, Clipping & Media

### Constraints & `Vec2 size` convention

Every `layout(elem, constraints)` must return a size inside `constraints` (`constraints.constrain(size)`). For widgets with a `Vec2 size` field:

- **Fill containers** (`0` = fill `constraints.max`): `Rectangle`, `Stack`, `Scroll`, `SplitPane`, `VirtualList`, `Table`, `ProgressBar` (x only), `DragFloat` (x only).
- **Wrap containers** (`0` = hug children): `Column`, `Row`, `Card`, `NineSlice`, `Tabs`, `Wrap`, `Grid`, `Button`, `Checkbox`, `Label`.

Helper constructors: `cui::tight(size)`, `cui::loose(max)`, `constraints.deflate(by)`, `constraints.constrain(wanted)`, `constraints.fill(size)`.

### Layout Helpers, Stretch & Conditional Builds

- `Column` / `Row` support `CrossAlign.STRETCH` (two-step CSS-flexbox stretch: fixed cross sizes propagate straight down; wrapping containers re-layout narrower/shorter non-`Spacer` children to match the container's cross extent).
- `Center` centers a single child in the available (or fixed `size`) box; `Constrained` applies extra `min_size` / `max_size` inside incoming constraints; `Card` also accepts `min_size` / `max_size` when wrapping.
- `Empty` is a zero-size, pointer-transparent leaf placeholder. Composites may also return `null` directly from `build()` (sized to `{0, 0}` with zero children) instead of building a dummy widget.

### 2-pass Flex (`Expanded` / `Spacer`)

`Row` and `Column` run a two-pass layout when any child is `Expanded` or `Spacer`: fixed children measure first, then remaining main-axis space is divided proportionally by `flex` (values `<= 0` default to `1.0`).

```c3
@tree((Row) { .gap = 8, .size = { 400, 32 }, .cross_align = CrossAlign.CENTER })
{
	@node((Label) { .text = "Name" });
	@tree((Expanded) { .flex = 1.0 })
	{
		@node((TextField) { .placeholder = "Enter name..." });
	};
	@node((Spacer) { .min_size = 8.0 });
	@node((Button) { .label = "OK" });
};
```

### Clipping & `Scroll`

- `Scroll` takes **one** content child (`children[0]`). `children[1]` is the vertical draggable thumb; `children[2]` is mounted only when `horizontal = true`.
- Set `horizontal = true` for 2D or horizontal scrolling (`Shift+wheel` scrolls horizontally). Set `no_vertical = true` for horizontal-only strips.
- **Never** put a fill-axis widget (e.g. a `Stack` with `size = 0`) along a `Scroll`'s `UNBOUNDED` axis (`1e9`).
- `Scroll.on_child_focused` automatically calls `scroll_into_view` when keyboard or gamepad focus moves to an off-screen child.

### Screen metrics (`Media`)

Call `elem.media()` (not a hard-coded window size) for popup placement and responsive layouts:
- `m.fraction({ 0.5, 1.0 })` — share of screen/pane.
- `m.clamp_rect(at, size)` — keep floating panels inside bounds.
- `m.drop(anchor, anchor_height, size)` — place dropdowns below or flip above.
- `AreaPane` publishes `elem.media_box`, so widgets inside split panes adapt to their pane automatically.

### Z-Layers (`OverlayStack`) & `raised`

- Use `OverlayStack` + `OverlayItem { .layer = BASE | HUD | WINDOW | MODAL | TOAST, .blocks_pointer = ... }` to keep HUDs, windows, modals, and toasts in deterministic paint and hit-test order regardless of construction order.
- Set `elem.raised = true` (from `build`/`layout`) for transient popups like open dropdowns that must paint and hit-test above following siblings inside the same container.

---

## 5. Reactive State, Theming & Tree Queries

### `provide` / `inherit` / `watch` / `invalidate`

```c3
struct AppState
{
	int score;
}

fn String score_text(Element* elem)
{
	AppState* s = elem.watch(AppState)!!; // subscribes during WatchLabel.layout
	return string::format(mem, "Score: %d", s.score);
}

// Setup:
AppState state = { .score = 0 };
ui.provide(&state);

// Later, when state mutates:
state.score += 10;
ui.invalidate(AppState); // re-layouts/repaints only watching elements
```

- `elem.inherit(T)` reads without subscribing (use inside event handlers or `update`).
- `elem.watch(T)` reads AND subscribes **only** inside `build`, `layout`, and `paint` (at most `MAX_WATCHES = 8` distinct `(type, hook)` pairs per element).
- Prefer **`WatchLabel`** over `LiveLabel` whenever state changes go through `ui.invalidate(T)` — zero per-frame polling and plays cleanly with `LoopMode.ON_DEMAND`.

### Global `Theme` & style convention

Provide a `Theme` (`widgets::DARK_THEME` or `widgets::LIGHT_THEME`, or a customized copy) once on the `Ui`:

```c3
Theme theme = widgets::DARK_THEME;
ui.provide(&theme);

// Live swap:
theme = widgets::LIGHT_THEME;
ui.invalidate(Theme);
```

Built-in widgets follow the **all-or-nothing style convention**: leaving a style struct zeroed (e.g. `height == 0` / `row_height == 0` / `width == 0`) makes `Style.resolved_for(elem)` pull from the watched `Theme`, falling back to `DEFAULT_*_STYLE` if no theme is provided. Passing a non-zero sentinel overrides the whole style struct instead of merging field-by-field.

### Lookups, tags & subtree modifiers

- Name unique elements with `.with_id("save")`, index shared elements with `.with_tag(i)` (read with `elem.find_tag() -> usz?`, distinguishing `0` from unset), attach borrowed context with `.with_data(&item)`, or heap-copy multi-field value context with `.with_value((TabRef){ ... })` (recover via `elem.data_as(T)` or walk parents with `elem.ancestor_data(T)`).
- Interactive widgets provide `*_elem` callbacks (`on_press`, `on_change_elem`, `on_commit_elem`, `on_submit_elem`) passing the owning `Element*` so shared callbacks can call `elem.find_tag()` / `elem.ancestor_data(T)`. (`Select` passes the `Select` host element and `VecField` passes the `VecField` host element.)
- Prefer holding `Element*` from `ui.find_id("x")` / `ui.find(T)` or using `ui.@modify_id("x", T; w) { ... };` (one walk instead of two).
- Use `ui.@walk`, `ui.@each`, and `ui.@each_id` when multiple elements share a type or id.
- Subtree modifiers cascade without relayout/repaint:
  - `with_opacity(a)` / `set_opacity(a)` — multiplies descendants' alpha (skips emitting at `0.0`).
  - `with_disabled(true)` / `set_disabled(true)` — dims the subtree **once** by `DISABLED_OPACITY` (`0.45`), blocks clicks/hover/focus/keys, preserves `ui.hovered` for tooltips, and lets wheel scroll bubble.
  - `set_hidden(true)` — hides from emit/hit-test and clears hover/capture/focus inside.

---

## 6. Input, Focus, Shortcuts & Drag-and-Drop

### Mouse & pointers

- Events hit-test in reverse paint order (respecting `raised`, `clips`, `hidden`, `ignores_pointer`, and transforms) and bubble upward until `on_mouse` returns `true`.
- Returning `true` on `PRESS` captures that mouse button until `RELEASE` (so drags keep working outside bounds).
- Call `elem.set_cursor(Cursor.POINTING_HAND)` from `on_hover` (or `on_mouse` during drags, or `mount` for an entire subtree). Always write the resting cursor back when ending a drag.
- Set `elem.ignores_pointer = true` on decorative overlays (`Label`, `RichText`, `WorldAnchor`, `ToastStack`) so they never create dead zones.

### Focus, `Tab` traversal & gamepad `NavAction`

- Mark interactive custom widgets `elem.focusable = true` in `mount()` and draw `widgets::paint_focus_ring(elem, painter, radii)` in `paint()` so keyboard/gamepad focus rings appear **only** when `ui.focus_visible` is true (never on mouse click).
- `Tab` / `Shift+Tab` traverses focusable elements automatically when the focused widget declines `Key.TAB`.
- Set `elem.focus_trap = true` on modal containers (`Dialog` sets this automatically while `open && modal`). In modal `on_key` handlers, return `false` for `Key.TAB` so focus cycles inside the trap.
- Feed gamepad/D-pad events via `InputFrame.nav` (`UP`, `DOWN`, `LEFT`, `RIGHT`, `ACCEPT`, `CANCEL`, `NEXT`, `PREV`).
- Use `ui.key_taken(key)` in your game loop to ignore keys consumed by a focused UI widget (e.g. typing in a `TextField`).

### Shortcuts

```c3
ui.bind_shortcut("ctrl+s", &save_doc)!!;
ui.bind_shortcut("ctrl+shift+z", &redo, scope: editor_panel)!!;
ui.bind_shortcut("f5", &run_scene, allow_in_text: true)!!;
```

- Shortcuts fire on key-down edges **after** focused widgets decline the key (unless `allow_in_text = true`).
- Scoped shortcuts prune automatically when `scope` is released.
- Use `cui::key_name(key)` and `cui::format_chord(key, mods, buf[..])` to display bindings; `KeybindButton` captures user-defined bindings while blocking `Tab` and global shortcuts.

### Drag-and-Drop

```c3
// Source (in on_mouse MOVE once DragTracker enters DRAGGING):
elem.ui.begin_drag({
	.kind = "asset",
	.tag = item_index,
	.data = &assets[item_index],
	.label = assets[item_index].name,
	.source = elem,
});

// Target widget:
fn bool Slot.on_drag_over(&self, Element* elem, DragPayload* payload, Vec2 pos) @dynamic
{
	return payload.kind == "asset";
}

fn bool Slot.on_drop(&self, Element* elem, DragPayload* payload, Vec2 pos) @dynamic
{
	if (try asset = payload.data_as(Asset)) self.assign(elem, asset);
	return true;
}
```

- Highlight targets using `elem.is_drop_target()` in `paint()`.
- Pressing `Esc` automatically cancels an active drag.

---

## 7. Custom Widgets & Painting

Implement only the hooks you need from `interface Widget`:
`mount`, `build`, `layout`, `paint`, `on_mouse`, `on_hover`, `on_key`, `update`, `on_child_focused`, `on_drag_over`, `on_drop`, `unmount`, `describe`.

### Custom painting widget

```c3
struct Meter (Widget)
{
	Vec2 size; // auto-sized by the node macros when no `layout` method exists
	float value; // 0..1
}

fn void Meter.paint(&self, Element* elem, Painter* painter) @dynamic
{
	Vec4 r = { 4, 4, 4, 4 };
	painter.rect({ 0, 0 }, elem.size, { .color = { 0.18, 0.20, 0.26, 1 }, .border_radius = r });
	float w = elem.size.x * math::clamp(self.value, 0.0f, 1.0f);
	if (w > 0)
	{
		painter.linear_gradient({ 0, 0 }, { w, elem.size.y },
			{ 0.95, 0.45, 0.15, 1 }, { 1.0, 0.72, 0.30, 1 },
			angle: 0.0f, border_radius: r);
	}
}
```

### Composite widget (with slots) & stateless `Builder`

A widget with `build()` returns **one** root element (via `@subtree(elem.ui)`) or `null` to render nothing. Any child nodes declared under it are saved in `elem.slots` and placed inside `build()` using `widgets::borrow_content(ui, elem.slots[0])`.

For stateless reactive views, use `widgets::Builder` with a plain `fn Element*(Element* elem)` instead of declaring a single-use `struct Foo (Widget) { char unused; }`. For single-child wrappers that do need a `layout()` hook, call `elem.layout_passthrough(constraints)`. For custom clickable cards or thumbnails, wrap the child in `widgets::Clickable` (left/right/double click, hover cursor, `Enter`/`Space`, `disabled`).

> **Hybrid widget trap:** If a widget implements **both** `build()` and `paint()` (like `Dialog`), `elem.request_paint()` only repaints its own drawings — call `elem.request_build()` explicitly to regenerate its child subtree.

### Painting primitives

All `Painter` coordinates are element-local pixels:
- `rect` (solid, border, rounded corners, optional `texture`, `color` tint, and `uv` sub-rect; zero-alpha `color` defaults to `WHITE` when textured)
- `linear_gradient` (`angle = 0` is `+x`, `HALF_PI` is `+y` down), `radial_gradient`
- `nine_slice` (`NineSliceStyle` keeps corners crisp at any panel size)
- `circle`, `ellipse`, `line`, `arc`, `rect_shadow`
- `polyline`, `bezier` (solid or dashed)
- `text`, `text_box` (`VISIBLE`, `ELLIPSIS`, `WRAP`; supports `outline_width`/`outline_color` and `shadow_offset`/`shadow_color`; falls back through `ui.add_font_fallback(...)`)
- `icon` (embedded SVG baked lazily into the SDF glyph atlas)

---

## 8. Motion & `ON_DEMAND` Loop Discipline

- For GPU-cheap movement, scale, or rotation without relayout/repaint, call `elem.set_transform(m)` (or `set_content_transform(m)` for pan/zoom viewports — `View2D.matrix()` builds it).
- For damped transitions use `Spring`, `Tween` (with `ease_linear`, `ease_in_quad`, `ease_out_quad`, `ease_in_out_quad`, `ease_out_cubic`, `ease_in_out_cubic`, `ease_out_back`), or wrap a child in `Animated`.
- Under `LoopMode.ON_DEMAND`, call `elem.ui.request_frame()` inside `update(dt)` **only while still moving or counting down**. Once settled, stop requesting frames so the thread sleeps at ~0% CPU.

---

## 9. Headless Testing & Automated Driving

CUI runs completely headless — no GPU or window required:

```c3
fn void test_button_click() @test
{
	Ui* ui = cui::new_ui({ 400, 200 });
	defer ui.free();
	ui.load_font("test/assets/DejaVuSans.ttf")!!;

	// build tree ...
	ui.flush();

	DriveTarget btn = ui.find_text("Apply")!!;
	ui.click(btn.center());
	ui.type_text("hello");
	ui.press_keys({ Key.LEFT_CTRL, Key.S });
}
```

- Helpers: `ui.synth`, `ui.click`, `ui.drag`, `ui.wheel`, `ui.hover`, `ui.type_text`, `ui.press_keys`, `ui.target_id`, `ui.find_text`, `ui.describe_tree(&out)`.
- Implement `Widget.describe` on custom widgets so agents and tests can inspect text, state, and sub-parts.
- Run fast tests during development: `c3c test unittest --test-noleak --warn-deprecation=no --test-quiet`.
- Run full leak-checked tests before shipping: `c3c test unittest --warn-deprecation=no --test-quiet`.

---

## 10. Idiomatic Patterns & AI Agent Checklist

### Avoid this boilerplate

| Don't write | Write instead |
| --- | --- |
| Custom `passthrough_layout` helper for single-child wrappers | Omit `layout()` (single-child passthrough is automatic), or call `elem.layout_passthrough(constraints)` |
| `struct ToolTag (Widget) { ToolKind kind; }` + wrapper `@tree` | `.with_tag(i)` / `.with_value(ctx)` + `elem.find_tag()` / `elem.ancestor_data(T)` with `on_press` / `on_*_elem` |
| Per-app `UiStrings` arena + `unmount()` on every composite | `elem.fmt(...)`, `elem.keep_str(...)`, `elem.keep_slice(...)` (freed automatically on rebuild/release) |
| `struct StatusBar (Widget) { char unused; }` | `Builder { .build_fn = &build_status_bar }` |
| Return `(Rectangle) { .size = { 0, 0 } }` to hide a composite (`0` fills!) | Return `null` from `build()` (or `@node((Empty) {})` inside a `@tree`) |
| Custom `Shell`/`VDock`/`PaneBody` layout structs | `Column` / `Row` with `CrossAlign.STRETCH` + `Expanded` |
| `seed_text_field()` helpers + `focused_once` in `update()` | `TextField { .initial_text = ..., .auto_focus = true, .select_on_focus = true }` |
| Hand-rolled `hovered`/`held`/`PRESS`/`RELEASE` click wrappers | `Clickable { .on_click, .on_press, .on_right_click, .on_double_click }` |
| `(void)elem;` / `(void)dt;` to silence unused parameters | Omit them — `c3c` does not warn on unused parameters by default; reserve `(void)` for discarding optionals (`T?`) |

### Checklist

- [ ] **No local `const` array slices** passed to widgets — use module globals or `elem.keep_slice(...)`.
- [ ] **Initialize long-lived containers with `mem`** (`init(mem, 0)`) and free them in `unmount` — zeroed containers silently use `tmem`.
- [ ] **Only free owned strings when `.len > 0`** (empty literal `""` is never heap-allocated).
- [ ] **Do not double-release `elem.children`** in `unmount` (e.g. `VirtualList.unmount` frees only `self.slots`, never `slot.elem`).
- [ ] **Import `std::math;`** in files referencing `Vec2`, `Vec3`, `Vec4`, or `math::*`.
- [ ] **Never put a fill-axis widget** along a `Scroll`'s `UNBOUNDED` axis.
- [ ] **Set `ignores_pointer = true`** on decorative overlays and HUD wrappers.
- [ ] **Use `request_build()`** (not `request_paint()`) to rebuild children of widgets that implement both `build()` and `paint()`.
- [ ] **Return `false` for `Key.TAB`** in modal `on_key` handlers; return `true` for all keys while a key-capture widget (`KeybindButton`) is listening.
- [ ] **Stop calling `request_frame()`** in `update()` once animations/timers settle.
- [ ] **Write C3 0.8.x syntax**: `excuse` (not `faultdef`), `constset` (not `constdef`), `sz` (not `isz`), braces on `else if`, `::` for type properties (`Type::size`, `float::max`), `(Pt){ 1, 2 }` in expressions, `<* *>` contracts with `:` on `@require` and no `:` on `@return`, tabs for indentation.
