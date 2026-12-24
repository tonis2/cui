# CUI API Reference

Compact symbol reference for **C3 0.8.x**. For concepts, ownership rules, and
patterns see [guide.md](guide.md); for Vulkan / `three.c3` hosting see
[embedding.md](embedding.md).

---

## Module `cui`

Core retained tree, painting, text, input, focus, shortcuts, drag-and-drop,
motion, gestures, and headless driving. No Vulkan or windowing dependency.

### Lifecycle, Tree & Context

| Symbol | Notes |
| --- | --- |
| `new_ui(Vec2 size) -> Ui*` | Allocates a `Ui` with root constraints `size`; free with `ui.free()` |
| `Ui.free()` | Releases tree (`unmount` hooks fire), canvas, text system, and `Ui` |
| `Ui.build(Element* root)` | Installs `root`, releasing any previous root |
| `Ui.mount(Widget w, Element* parent = null) -> Element*` | Imperatively attaches a caller-owned widget pointer |
| `Ui.unmount(Element* elem)` | Detaches and releases `elem` and its subtree |
| `Ui.resize(Vec2 size)` | Updates root constraints and schedules full relayout |
| `Ui.process_input(InputFrame frame, float dt)` | Updates `ui.input`, dispatches hover/mouse/drag/key/nav/shortcuts, ticks `update(dt)`, resolves `ui.cursor` |
| `Ui.flush()` | Runs pending build → layout → paint + emit passes into `ui.canvas` |
| `Ui.request_frame()` / `Ui.request_frame_paint()` | Wakes `ON_DEMAND` loops (with or without canvas re-emit) |
| `Ui.provide(any value)` | Registers a borrowed value by type (newest wins) |
| `Ui.inherit($Type) -> $Type*?` | Looks up provided value (`NOT_PROVIDED` fault on miss) |
| `Ui.invalidate($Type)` | Invalidates every element that watched `$Type` in the phase it read it |
| `Ui.@node(widget, ...)` | Detached node builder; extra args are `Element*` children |
| `@canvas(ui) { ... };` | `@builtin` scope installing its single root node |
| `@subtree(ui) { ... }` | `@builtin` scope returning its detached root `Element*` |
| `@tree(widget) { ... };` | `@builtin` container scope inside `@canvas`/`@subtree` |
| `@node(widget, ...)` | `@builtin` leaf node; extra args are child **widgets** (values/pointers) |
| `Element.append(child)` / `move_child(from, to)` / `bring_to_front()` | Mutates child order and requests layout/paint |

### Element Helpers, State & Queries

| Symbol | Notes |
| --- | --- |
| `with_id(String)` / `has_id(String)` | Borrowed lookup name |
| `with_tag(usz)` / `find_tag() -> usz?` | Numeric index/code (`has_tag` distinguishes `0` from unset; `find_tag` walks ancestors, `TAG_NOT_FOUND` on miss) |
| `with_data(any)` / `with_value(val)` | Borrowed payload (`with_data`) or heap-copied value surviving rebuilds (`with_value`, freed on release/overwrite) |
| `data_as($Type)` / `ancestor_data($Type) -> $Type*?` | Typed lookup on self or walking ancestors (`BAD_USER_DATA` excuse on miss/mismatch) |
| `fmt(String, args...)` / `keep_str(String)` / `keep_slice(slice)` / `clear_owned()` | Element-scoped heap strings/slices (`build_allocs`); cleared before each rebuild and freed on release |
| `layout_passthrough(Constraints) -> Vec2` | Single-child constraint passthrough at `{0, 0}`, or clamped zero when empty |
| `with_opacity(float)` / `set_opacity(float)` | Subtree opacity in `[0, 1]` (re-emits only; skips emit at `0`) |
| `with_disabled(bool)` / `set_disabled(bool)` / `is_disabled()` | Dims subtree once (`DISABLED_OPACITY = 0.45`), blocks input except tooltip hover & wheel scroll |
| `set_hidden(bool)` | Hides from emit/hit-test and clears hover/capture/focus inside |
| `set_offset(Vec2)` | Positions child under `Stack` without repaint |
| `set_cursor(Cursor)` | Preferred pointer shape while hovered (`DEFAULT` inherits) |
| `with_focusable(bool)` / `with_focus_trap(bool)` / `is_focused()` / `request_focus()` | Focus traversal participation & modal trapping |
| `request_build()` / `request_layout()` / `request_paint()` | Explicit invalidation (`request_paint` routes to `request_build` only on build-only composites) |
| `widget_as($Type)` / `is_widget($Type)` / `ancestor($Type)` | Typed widget access & ancestor walk |
| `inherit($Type)` / `watch($Type)` | Read (or read + subscribe in `build`/`layout`/`paint`; max `MAX_WATCHES = 8`) |
| `contains_local(Vec2)` | Tests element-local point against `[0, size)` |
| `Ui.find($Type)` / `Ui.find_id(String)` / `Element.find_id(String)` | First matching `Element*` (`WIDGET_NOT_FOUND` fault on miss) |
| `Ui.get_widget($Type)` / `Ui.get_widget_id(String, $Type)` | One-shot typed widget lookup |
| `Ui.@modify($Type; w) { ... };` / `Ui.@modify_id(id, $Type; w) { ... };` | Single-walk find + mutate + `request_paint()` |
| `Ui.@walk(; elem) { ... };` / `Ui.@each($Type; elem)` / `Ui.@each_id(id; elem)` | Allocation-free pre-order tree visitors |
| `@is_widget(#expr)` / `@is_widget_type($Type)` | `@builtin` compile-time interface checks |

### `interface Widget` (all methods `@optional`)

- `mount(Element* elem)` — ran once before first layout; parent chain is wired.
- `build(Element* elem) -> Element*` — returns one subtree (`@subtree`), or `null` to size to `{0, 0}`; declared children sit in `elem.slots`.
- `layout(Element* elem, Constraints constraints) -> Vec2` — sizes/places children via `layout_child`/`place_child`/`layout_children`.
- `paint(Element* elem, Painter* painter)` — draws element-local primitives.
- `on_mouse(Element* elem, MouseEvent event) -> bool` — return `true` to consume (consuming `PRESS` captures until `RELEASE`).
- `on_hover(Element* elem, bool entered)` — pointer entered/left deepest element.
- `on_key(Element* elem, KeyEvent event) -> bool` — key edge delivered to focused element, bubbling up.
- `update(Element* elem, float dt)` — per-frame tick (call `ui.request_frame()` only while animating in `ON_DEMAND`).
- `on_child_focused(Element* elem, Element* target)` — notified on ancestors when keyboard/nav focus lands on a descendant.
- `on_drag_over(Element* elem, DragPayload* payload, Vec2 pos) -> bool` — return `true` to accept payload.
- `on_drop(Element* elem, DragPayload* payload, Vec2 pos) -> bool` — delivered to accepted target on release.
- `unmount(Element* elem)` — free owned heap memory / containers here.
- `describe(Element* elem, Description* out)` — text, value, and parts for `describe_tree` / `find_text`.

### Geometry, Media, Transforms & Color

- `Constraints`: `min`, `max`; `tight(Vec2)`, `loose(Vec2)`, `constrain(Vec2)`, `deflate(Vec2)`, `fill(Vec2)`. `UNBOUNDED = 1e9`.
- `Media`: `size`, `origin`, `pixel_ratio`; `Ui.media()`, `Element.media()`, `fraction(Vec2)`, `clamp_rect(Vec2 at, Vec2 size)`, `drop(Vec2 anchor, float anchor_height, Vec2 size)`. Publish sub-screens by setting `elem.media_box` inside `layout()`.
- Transforms: `Element.set_transform(Matrix4f)`, `Element.set_content_transform(Matrix4f)` (children only), `to_local(Vec2)`, `to_screen(Vec2)`, `window_box() -> Vec4`, `transform_point`, `untransform_point`, `transform_box`, `intersect_box`.
- `Color` (`typedef Vec4`): `WHITE`, `Color.dim(float amount)`.

### `Painter`, Drawing Contract & `TextSystem`

- Types: `Texture` (`NO_TEXTURE = 0`), `DrawingKind` (`RECT`, `ELLIPSE`, `LINE`, `ARC`, `SHADOW`, `GLYPH`), `DrawingFlags` (`NONE`, `GRADIENT_LINEAR`, `GRADIENT_RADIAL`), `Drawing` (112 bytes, mirrors `src/shaders/shader.shady`), `ClipEntry`, `Canvas`.
- Style structs:
  - `RectStyle`: `color`, `border_color`, `border_width`, `border_radius` (`{TL,TR,BR,BL}`), `texture`, `uv`
  - `CircleStyle`: `color`, `border_color`, `border_width`, `texture`, `uv`
  - `NineSliceStyle`: `texture`, `tex_size`, `uv`, `left`, `top`, `right`, `bottom`, `tint`
  - `TextStyle`: `font`, `size`, `color`, `outline_width`, `outline_color`, `shadow_offset`, `shadow_color`
  - `TextOverflow`: `VISIBLE`, `ELLIPSIS`, `WRAP`
- `Painter` methods: `rect`, `linear_gradient`, `radial_gradient`, `nine_slice`, `circle`, `ellipse`, `line`, `arc`, `rect_shadow`, `polyline`, `bezier`, `text`, `text_box`, `icon`.
- Path helpers: `flatten_bezier`, `bezier_point`, `bezier_distance`, `segment_distance`.
- `TextSystem` / Fonts: `Ui.load_font(path) -> FontId?`, `Ui.load_font_bytes(data) -> FontId?`, `Ui.add_font_fallback(FontId)`, `Ui.clear_font_fallbacks()`, `measure(FontId, String, float size = 0)`, `measure_box(FontId, String, float size, float max_w, TextOverflow)`, `ascent(FontId, float size = 0)`, `line_stride(FontId, float size = 0)`, `fit(FontId, String, float size, float max_w)`, `line_break(...)`.

### Input, Focus, Shortcuts, DnD & Clipboard

- Enums/Structs: `MouseButton` (`LEFT`, `RIGHT`, `MIDDLE`), `MouseEventKind` (`PRESS`, `RELEASE`, `MOVE`, `SCROLL`), `MouseEvent` (`kind`, `button`, `mods`, `clicks`, `pos`, `absolute`, `scroll`, `scroll_x`, `scroll_precise`), `Modifiers` (`shift`, `ctrl`, `alt`, `super`, `none()`, `equals(other)`), `KeyEvent` (`key`, `down`), `Cursor` (`DEFAULT`, `ARROW`, `POINTING_HAND`, `IBEAM`, `CROSSHAIR`, `OPEN_HAND`, `CLOSED_HAND`, `RESIZE_H`, `RESIZE_V`), `Key` (X11 keycodes), `NavAction` (`NONE`, `UP`, `DOWN`, `LEFT`, `RIGHT`, `ACCEPT`, `CANCEL`, `NEXT`, `PREV`), `Input`, `InputFrame`.
- Queries/Control: `Input.key_down(Key)`, `Input.modifiers()`, `Ui.key_taken(Key)`, `Ui.set_focus(Element*, bool show_ring = false)`, `Ui.focus_step(int delta)`, `Ui.focus_dir(Vec2 dir)`, `Ui.navigate(NavAction)`.
- Shortcuts (`OnShortcut = fn void(Ui*)`): `Ui.bind_shortcut(chord, action, scope = null, allow_in_text = false)!`, `Ui.bind_key(key, mods, action, scope = null, allow_in_text = false)`, `Ui.unbind_shortcuts(scope = null)`, `is_modifier_key(Key)`, `key_name(Key)`, `format_chord(Key, Modifiers, char[] buf, empty_label = "Unbound")`, `key_from_name(String)!`, `keys_from_chord(String, Key[] out)!`.
- Drag-and-Drop: `DragPayload` (`kind`, `tag`, `data`, `label`, `source`, `data_as($Type)`), `Ui.begin_drag(DragPayload, MouseButton = LEFT)`, `Ui.cancel_drag()`, `Ui.is_dragging()`, `Element.is_drop_target()`.
- Clipboard: `Clipboard` (`ClipboardRead read`, `ClipboardWrite write`, `void* user`), `Ui.clipboard_write(String)`, `Ui.clipboard_read(Allocator) -> String`.

### Motion, Gestures & Headless Driving

- Motion: `EaseFn`, `ease_linear`, `ease_in_quad`, `ease_out_quad`, `ease_in_out_quad`, `ease_out_cubic`, `ease_in_out_cubic`, `ease_out_back`, `Spring` (`snap`, `settled`, `step`), `Tween` (`start`, `value`, `step`).
- Gestures: `DragTracker` (`DragState`: `IDLE`, `PENDING`, `DRAGGING`; `press`, `move`, `release`, `cancel`, `active`, `dragging`, `delta`), `SelectMode` (`REPLACE`, `ADD`, `TOGGLE`), `select_mode(Modifiers)`, `Selection` (`has`, `apply`, `remove`, `clear`, `len`, `free`), `box_between`, `boxes_overlap`, `View2D` (`scale`, `to_screen`, `to_plane`, `matrix`, `pan_by`, `zoom_at`, `frame`), `wheel_zoom_factor`.
- Driving/Testing: `Description` (`text`, `value`, `part`), `DriveTarget` (`element`, `min`, `max`, `label`, `center()`), `Ui.synth`, `click`, `drag`, `wheel`, `hover`, `type_text`, `press_keys`, `target_id` (`NO_SUCH_TARGET`), `find_text`, `describe_tree`, `named_at`.

---

## Module `cui::widgets`

All built-in style structs follow the all-or-nothing convention: leave the
struct zeroed so `Style.resolved_for(elem)` pulls from the watched `Theme`
before `DEFAULT_*_STYLE` (`Style.resolved()` skips `Theme`).

### Theme & Shared Helpers

- `Theme`, `DARK_THEME`, `LIGHT_THEME`, `theme_of(Element*) -> Theme*?`, `focus_ring_color(Element*)`, `paint_focus_ring(Element*, Painter*, Vec4 radius = {4,4,4,4})`.
- Helpers: `Insets`, `insets_all(float)`, `MainAlign` (`START`, `CENTER`, `END`, `SPACE_BETWEEN`), `CrossAlign` (`START`, `CENTER`, `END`, `STRETCH`), `align_in(...)`, `borrow_content(Ui*, Element*)`.
- Common callbacks: `OnClick = fn void(Ui*)`, `OnPress = fn void(Element*)`, `OnToggle = fn void(Ui*, bool)`, `OnToggleElem = fn void(Element*, bool)`, `OnIndex = fn void(Ui*, usz)`, `OnIndexElem = fn void(Element*, usz)`, `OnText = fn void(Ui*, String)`, `OnTextElem = fn void(Element*, String)`, `OnSlide = fn void(Ui*, float)`, `OnSlideElem = fn void(Element*, float)`, `OnVecChangeElem = fn void(Element*, Vec4)`, `OnColorElem = fn void(Element*, Color)`, `OnKeybindElem = fn void(Element*, Key, Modifiers)`, `WidgetBuilder = fn Element*(Element*)`, `LiveTextFn = fn String(Element*)`, `ViewBuilder = fn Element*(Ui*)`, `ViewBuilderCtx = fn Element*(Ui*, any ctx)`.

### Layout, Surface & Navigation

| Widget | Purpose / key fields |
| --- | --- |
| `Rectangle` | Styled SDF box (`size`, `RectStyle style`) |
| `Column` / `Row` | 1D stack + 2-pass flex (`gap`, `size`, `main_align`, `cross_align`) |
| `Expanded` / `Spacer` | Flex share (`flex`) and flexible gap (`flex`, `min_size`) inside `Row`/`Column` |
| `Padding` | Single-child insets (`insets`) |
| `Stack` | Overlapping absolute container (`size`; place children with `set_offset`) |
| `Empty` | Zero-size, pointer-transparent leaf placeholder |
| `Builder` | Stateless composite wrapper backed by `WidgetBuilder build_fn` (may return `null`) |
| `Center` | Fills space (unless `size` fixes an axis) and centers its single child |
| `Constrained` | Applies extra `min_size` / `max_size` around a single child within incoming constraints |
| `Card` | Content-wrapping panel with optional shadow (`size`, `min_size`, `max_size`, `style`, `insets`, `shadow`, `shadow_color`) |
| `NineSlice` | Content-wrapping 9-slice textured panel (`size`, `NineSliceStyle style`, `insets`) |
| `Clip` | Rounded SDF clip wrapper (`radii`) |
| `Anchored` | Pins child to edge/corner (`h`, `v`, `margin`), transparent to pointer |
| `Scroll` | Clipped 2D viewport with draggable thumbs (`horizontal`, `no_vertical`, `step`, `radii`, `set_scroll`, `scroll_into_view`) |
| `Grid` / `Wrap` | Uniform grid (`cell`, `gap_x`, `gap_y`) and wrapping flow (`gap_x`, `gap_y`, `cross_align`) |
| `Tabs` | Tab strip with optional state-preserving child pages (`labels`, `active`, `on_change`, `on_change_elem`, `TabsStyle`) |
| `SplitPane` | Two-pane draggable divider (`axis`, `ratio`, `first_px`, `fixed_first`, `min_first`, `min_second`, `on_change`) |
| `OverlayStack` / `OverlayItem` | Stably z-sorted layers (`OverlayLayer`: `BASE`, `HUD`, `WINDOW`, `MODAL`, `TOAST`; `blocks_pointer`) |
| `Animated` | Spring-driven `set_transform` (+ optional `opacity`) wrapper (`offset`, `scale`, `rotation`, `stiffness`, `damping`, `snap`) |

### Controls & Inspectors

| Widget | Purpose / key fields |
| --- | --- |
| `Clickable` | Single-child passthrough click wrapper (`on_click`, `on_press`, `on_right_click`, `on_double_click`, `cursor`, `disabled`, `Enter`/`Space`) |
| `Button` | Focusable click button (`label`, `style`, `hover_style`, `press_style`, `label_style`, `on_click`, `on_press`) |
| `Checkbox` | Focusable toggle box (`label`, `checked`, `on_change`, `on_change_elem`, `CheckboxStyle`) |
| `ToggleButton` | Latching toggle button (`on`, `label`, `on_change`, `on_change_elem`, `SegmentedStyle`) |
| `Segmented` | Mutual-exclusion option strip (`options`, `selected`, `on_change`, `on_change_elem`, `SegmentedStyle`) |
| `Icon` / `IconButton` | SVG icon leaf and clickable icon button (`svg`, `active`, `danger`, `dimmed`, `disabled`, `on_click`, `on_press`) |
| `IconStrip` | Compact grouped icon toggle/action strip (`cells`, `paint_icon`, `IconStripStyle`) |
| `Slider` | Focusable track slider (`label`, `value`, `min`, `max`, `step`, `curve`, `decimals`, `on_change`, `on_commit`, `on_change_elem`, `on_commit_elem`) |
| `DragFloat` | Scrubbable + click-to-type numeric field (`label`, `suffix`, `accent`, `value`, `min`, `max`, `speed`, `step`, `on_change`, `on_commit`, `on_change_elem`, `on_commit_elem`) |
| `VecField` | 2–4 `DragFloat` row (`components`, `value`, `label`, `label_width`, `axis_labels`, `axis_accents`, `set_value`, `vec2`/`vec3`/`vec4`, `OnVecChange`, `on_change_elem`, `on_commit_elem` receiving `VecField` host) |
| `ColorPicker` | HSVA square + hue/alpha bars + swatch + hex input (`value`, `hide_alpha`, `set_color`, `OnColor`, `on_change_elem`, `on_commit_elem`). Helpers: `INVALID_COLOR`, `rgb_to_hsv`, `hsv_to_rgb`, `parse_hex_color`, `format_hex_color` |
| `KeybindButton` | Press-any-key / chord capture button (`key`, `mods`, `chord`, `clearable`, `placeholder`, `prompt`, `OnKeybind`, `on_change_elem`) |
| `TextField` | Single/multiline editable text with selection, undo/redo, clipboard (`placeholder`, `initial_text`, `auto_focus`, `select_on_focus`, `multiline`, `value`, `set_text`, `on_change`, `on_submit`, `on_change_elem`, `on_submit_elem`) |
| `Disclosure` | Collapsible header + content (`label`, `expanded`, `on_change`, `on_change_elem`, `DisclosureStyle`) |
| `Steps` | Breadcrumb/pipeline step indicator (`steps`, `current`, `on_click`, `StepsStyle`) |

### Text, Feedback, HUD & World Anchoring

| Widget | Purpose / key fields |
| --- | --- |
| `Label` | Pointer-transparent SDF text (`text`, `font`, `size`, `color`, `overflow`, `outline_*`, `shadow_*`) |
| `LiveLabel` | Per-frame polling label (`text_of` returns `mem`-owned `String` or `""`) |
| `WatchLabel` | Reactive zero-polling label (`text_of` runs inside `layout` watch scope; returns `mem`-owned `String` or `""`) |
| `RichText` | Inline `TextSpan` runs + SVG icons + wrapping + typewriter (`spans`, `no_wrap`, `typewriter`, `chars_per_sec`, `start_typewriter`, `reveal_all`, `total_chars`, `is_revealed`) |
| `ProgressBar` | Linear or segmented bar with optional gradient & `ghost` trail (`value`, `ghost`, `segments`, `label`, `ProgressBarStyle`) |
| `RadialGauge` | Circular arc progress gauge (`value`, `label`, `custom_start`, `start_angle`, `RadialGaugeStyle`) |
| `Tooltip` / `TooltipHost` | Hover delay tooltip overlay (`tip(text, hint)`, `tip_probe(probe)`, `tooltip_shown`, `tooltip_hint`) |
| `ToastStack` | Corner notification tray (`corner`, `margin`, `max_visible`, `no_pause_on_hover`, `push`, `dismiss`, `clear`, `count`; `ToastKind`: `INFO`, `SUCCESS`, `WARNING`, `ERROR`) |
| `WorldAnchor` | 3D-to-2D HUD marker pinned to `world_pos` watching `WorldCamera` (`clamp_to_edge`, `edge_margin`, `hide_off_screen`, `align_x`/`align_y`, `ndc_y_down`, `projected`). Helper: `project_world_point` |

### Data Views, Menus, Dialogs & Editors

| Widget | Purpose / key fields |
| --- | --- |
| `VirtualList` | O(visible) scrolling list in `paint_row` or pooled `build_row` mode (`item_count`, `row_height`, `overscan`, `set_scroll`, `scroll_to`, `select`, `clear_selection`, `invalidate_rows`) |
| `Table` | Sticky sortable/resizable virtualized data grid (`columns`, `row_count`, `cell_text`, `paint_cell`, `SortDir`, `CellAlign`, `OnTableSort`, `on_select`, `on_double_click`, `column_width`, `set_scroll`, `scroll_to`, `select`) |
| `Tree` / `EmptyStateTree` | Flat-list indented tree with icons, toggles, double-click, keyboard nav (`rows`, `selected`, `on_select`, `on_toggle`, `on_context`, `on_row_toggle`, `on_pick`, `on_double_click`, `TreeRow.owned`, `free_tree_rows`) |
| `FileBrowser` | Directory browser widget (`directory`, `go_to`, `FileBrowserStyle`) |
| `MenuBar` / `Select` | Top menu bar and dropdown selector (`Menu`, `MenuItem`, `MenuQuery`, `PopupPanel`, `Select.on_change_elem` receiving `Select` host) |
| `ContextMenu` | Pointer-anchored searchable popup menu (`items`, `searchable`, `open_at`, `on_choose`, `on_dismiss`) |
| `Dialog` | Floating/modal draggable titled panel (`title`, `body`, `body_ctx`, `content`, `open`, `modal`, `close_outside`, `popup`, `set_open`, `toggle`) |
| `ConfirmDialog` / `ChoiceDialog` | Prebuilt modal confirmation and multi-button choice dialogs (built on `Question`) |
| `AreaHost` / `AreaLayout` | Recursive split-pane + tabbed dock host publishing `media_box` (`init`, `free`, `split_leaf`, `close_leaf`, `merge_split`) |
| `CurvePlot` | Interactive curve/keyframe editor (`series`, `points`, `handles`, zoom/pan/snap callbacks) |
| `NodeGraph` | Pannable/zoomable node editor (`nodes`, `ports`, `wires`, `NodeCard`, `PortRow`, `View2D`, wire/selection callbacks) |

---

## Module `cui::icons`

Embedded SVG strings for `Painter.icon`, `Icon`, `IconButton`, `RichText`, and `Tree`:

`CHECK`, `CHEVRON_RIGHT`, `CHEVRON_DOWN`, `CLOSE`, `TREE_SCENE`, `TREE_MODEL`,
`TREE_MESH`, `TREE_SKELETON`, `TREE_LIGHT`, `TREE_CAMERA`, `TREE_EYE`, `TREE_EYE_SHUT`.

---

## Module `cui::camera`

- `Camera`: `target`, `eye`, `perspective`, `view`
- `camera::new(target, eye, aspect, view = 45, min_zoom = 0.1, max_zoom = 500) -> Camera`
- `Camera.ui_view() -> Matrix4f` — scales canvas coordinates to land 1:1 on pixels.

---

## Module `cui::vulkan`

- `LoopMode`: `CONTINUOUS`, `ON_DEMAND`
- `SceneRecorder = fn void?(void* ctx, CommandBuffer cmd, Extent2D extent)`
- `vulkan::new(window_size = {800, 600}, enable_debug = false, loop_mode = CONTINUOUS, clear_color = {0,0,0,1}, quit_on_escape = true, title = DEFAULT_TITLE) -> Renderer?`
- `Renderer`: `canvas`, `window_size`, `extent`, `pixel_ratio`, `loop_mode`, `scene`, `scene_ctx`, `clear_color`, `quit_on_escape`, `device`, `allocator`, `graphics_queue`, `depth_format`; methods `frame(Ui*) -> bool?`, `load_image(String)`, `load_pixels(char[], uint w, uint h)`, `request_screenshot(String)`, `free()`.
- `CANVAS_SLOTS = 2`
- `vulkan::new_canvas_pass(device, &allocator, queue, color_format, depth_format, window_size) -> CanvasPass?`
- `CanvasPass`: `upload(Ui*, Vec2 window_size)!`, `record(CommandBuffer, Extent2D)!`, `load_image(String)`, `load_pixels(char[], uint w, uint h, bool linear = false)`, `update_pixels(Texture, char[], uint w, uint h, bool linear = false)`, `free()`.
