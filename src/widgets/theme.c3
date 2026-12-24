<*
 Global UI theme provided via `Ui.provide` and read lazily with `elem.watch(Theme)`.

 Built-in widgets keep their explicit per-widget style override fields; when a
 widget's style is left zeroed, its `resolved_for(elem)` helper falls back to
 the provided `Theme` before `DEFAULT_*_STYLE`. Calling `ui.invalidate(Theme)`
 after mutating the theme repaints or relayouts only watching widgets.
*>
module cui::widgets;
import cui;
import std::math;

<*
 Palette and typography defaults shared across built-in widgets.
*>
struct Theme
{
	Color surface; // window/canvas backdrop and strip backgrounds
	Color panel; // floating cards, dialogs, dropdown panels
	Color control; // resting buttons, inputs, tracks, checkboxes
	Color hover; // hovered controls and rows
	Color active; // pressed/open controls
	Color border; // subtle dividers and outlines
	Color accent; // primary highlight (selection, focus ring, checked fill)
	Color accent_hover; // hovered accent state
	Color on_accent; // text/icons drawn over `accent`
	Color text; // primary text and icons
	Color muted; // secondary labels, placeholders, disabled ink
	Color danger; // destructive accents
	Color danger_bg; // hover tint behind destructive actions
	Color success; // completed / positive state
	Color shadow; // drop shadow color
	FontId font; // default font id (0 = first loaded font)
	float text_size; // default em size in px (0 = 13.0)
	float radius; // default corner radius in px (0 = 6.0)
}

<*
 Dark palette matching CUI's built-in `DEFAULT_*_STYLE` defaults.
*>
const Theme DARK_THEME = {
	.surface = { 0.13, 0.14, 0.18, 1.0 },
	.panel = { 0.16, 0.17, 0.22, 1.0 },
	.control = { 0.20, 0.22, 0.28, 1.0 },
	.hover = { 0.28, 0.31, 0.40, 1.0 },
	.active = { 0.22, 0.24, 0.31, 1.0 },
	.border = { 0.28, 0.30, 0.38, 1.0 },
	.accent = { 0.95, 0.60, 0.20, 1.0 },
	.accent_hover = { 1.0, 0.70, 0.34, 1.0 },
	.on_accent = { 0.05, 0.06, 0.09, 1.0 },
	.text = { 0.92, 0.93, 0.95, 1.0 },
	.muted = { 0.55, 0.58, 0.66, 1.0 },
	.danger = { 0.95, 0.42, 0.42, 1.0 },
	.danger_bg = { 0.38, 0.16, 0.18, 1.0 },
	.success = { 0.36, 0.72, 0.45, 1.0 },
	.shadow = { 0.0, 0.0, 0.0, 0.45 },
	.text_size = 13.0,
	.radius = 6.0,
};

<*
 High-contrast light palette for desktop tools and bright interfaces.
*>
const Theme LIGHT_THEME = {
	.surface = { 0.93, 0.94, 0.96, 1.0 },
	.panel = { 0.98, 0.98, 0.99, 1.0 },
	.control = { 0.87, 0.89, 0.92, 1.0 },
	.hover = { 0.80, 0.83, 0.88, 1.0 },
	.active = { 0.74, 0.78, 0.84, 1.0 },
	.border = { 0.72, 0.75, 0.81, 1.0 },
	.accent = { 0.18, 0.47, 0.88, 1.0 },
	.accent_hover = { 0.26, 0.55, 0.95, 1.0 },
	.on_accent = { 0.98, 0.99, 1.0, 1.0 },
	.text = { 0.10, 0.12, 0.16, 1.0 },
	.muted = { 0.42, 0.46, 0.54, 1.0 },
	.danger = { 0.82, 0.22, 0.22, 1.0 },
	.danger_bg = { 0.96, 0.84, 0.84, 1.0 },
	.success = { 0.18, 0.58, 0.30, 1.0 },
	.shadow = { 0.0, 0.0, 0.0, 0.18 },
	.text_size = 13.0,
	.radius = 6.0,
};

<*
 Returns the provided `Theme` and watches it for invalidations from the active hook.

 @param elem : `The element querying the theme.`
 @return `Pointer to the provided theme.`
 @return? cui::NOT_PROVIDED : `No Theme has been provided on elem.ui.`
*>
fn Theme*? theme_of(Element* elem) => elem.watch(Theme);

fn float Theme.base_text_size(self) => self.text_size > 0.0f ? self.text_size : 13.0f;
fn float Theme.base_radius(self) => self.radius > 0.0f ? self.radius : 6.0f;

<*
 Returns the focus ring color from the active `Theme` or CUI's default accent.

 @param elem : `The focused element querying the ring color.`
 @return `Opaque accent color for the focus outline.`
*>
fn Color focus_ring_color(Element* elem)
{
	if (try theme = theme_of(elem)) return theme.accent;
	return DARK_THEME.accent;
}

<*
 Paints a 2px keyboard/gamepad focus outline around `elem` when it is focused
 and `elem.ui.focus_visible` is true.

 @param elem : `The element being painted.`
 @param painter : `Painter collecting this element's drawings.`
 @param radius : `Corner radii matching the widget border.`
*>
fn void paint_focus_ring(Element* elem, Painter* painter, Vec4 radius = { 4.0, 4.0, 4.0, 4.0 })
{
	if (!elem.is_focused() || !elem.ui.focus_visible) return;
	painter.rect(
		{ 0.0, 0.0 },
		elem.size,
		{
			.border_color = focus_ring_color(elem),
			.border_width = 2.0,
			.border_radius = radius,
		}
	);
}

<*
 Uniform corner radius vector derived from `self.radius`.

 @return `Per-corner radii {r, r, r, r}.`
*>
fn Vec4 Theme.radii(self)
{
	float r = self.base_radius();
	return { r, r, r, r };
}

fn CheckboxStyle Theme.checkbox_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	return {
		.color = self.control,
		.hover_color = self.hover,
		.checked_color = self.accent,
		.mark = self.on_accent,
		.text_color = self.text,
		.border_radius = { r, r, r, r },
		.font = self.font,
		.text_size = self.base_text_size() + 1.0f,
		.box = 16.0,
		.gap = 8.0,
	};
}

fn SliderStyle Theme.slider_style(self)
{
	float r = self.base_radius() > 3.0f ? 3.0f : self.base_radius();
	return {
		.track = self.control,
		.fill = self.accent,
		.hover_fill = self.accent_hover,
		.handle = self.text,
		.label_color = self.text,
		.value_color = self.muted,
		.dim_color = self.muted.dim(0.8f),
		.font = self.font,
		.text_size = self.base_text_size(),
		.height = 22.0,
		.track_height = 6.0,
		.handle_width = 10.0,
		.label_width = 78.0,
		.value_width = 54.0,
		.gap = 8.0,
		.border_radius = { r, r, r, r },
	};
}

fn TextFieldStyle Theme.text_field_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	Color sel = self.accent;
	sel.w = 0.35f;
	return {
		.background = self.surface,
		.border = self.border,
		.border_focused = self.accent,
		.text = self.text,
		.placeholder = self.muted,
		.caret = self.text,
		.selection = sel,
		.border_width = 1.0,
		.border_radius = { r, r, r, r },
		.padding = { 8.0, 6.0 },
		.text_size = self.base_text_size(),
		.caret_width = 1.0,
	};
}

fn IconButtonStyle Theme.icon_button_style(self)
{
	return {
		.fill = { 0.0, 0.0, 0.0, 0.0 },
		.hover = self.hover,
		.press = self.active,
		.active = self.accent,
		.danger_hover = self.danger_bg,
		.danger_press = self.danger_bg.dim(0.8f),
		.ink = self.text,
		.hover_ink = self.text,
		.active_ink = self.on_accent,
		.danger_ink = self.danger,
		.dim_ink = self.muted,
		.border_radius = self.radii(),
		.size = { 28.0, 28.0 },
		.icon_size = 16.0,
	};
}

fn DisclosureStyle Theme.disclosure_style(self)
{
	return {
		.background = self.surface,
		.header = self.panel,
		.header_hover = self.hover,
		.border = self.border,
		.text = self.text,
		.mark = self.muted,
		.radius = self.radii(),
		.header_height = 32.0,
		.text_size = self.base_text_size() + 1.0f,
		.padding = 10.0,
		.gap = 8.0,
		.border_width = 1.0,
	};
}

fn SegmentedStyle Theme.segmented_style(self)
{
	return {
		.fill = self.control,
		.hover = self.hover,
		.selected = self.accent,
		.border = self.border,
		.text = self.text,
		.selected_text = self.on_accent,
		.border_radius = self.radii(),
		.font = self.font,
		.text_size = self.base_text_size(),
		.pad_x = 10.0,
		.height = 28.0,
	};
}

fn MenuStyle Theme.menu_style(self)
{
	return {
		.bar_color = self.surface,
		.bar_border = self.border,
		.panel_color = self.panel,
		.panel_border = self.border,
		.hover_color = self.hover,
		.open_color = self.active,
		.text_color = self.text,
		.dim_color = self.muted,
		.font = self.font,
		.text_size = self.base_text_size() + 1.0f,
		.bar_height = 28.0,
		.item_height = 26.0,
		.pad_x = 12.0,
	};
}

fn DialogStyle Theme.dialog_style(self)
{
	return {
		.panel_color = self.panel,
		.panel_border = self.border,
		.title_color = self.surface,
		.text_color = self.text,
		.dim_color = self.muted,
		.hover_color = self.hover,
		.scrim_color = self.shadow,
		.font = self.font,
		.text_size = self.base_text_size() + 1.0f,
		.title_height = 30.0,
		.pad_x = 14.0,
		.pad_y = 12.0,
		.radius = self.base_radius() + 2.0f,
		.shadow = 18.0,
		.min_width = 220.0,
	};
}

fn ConfirmButtonStyle Theme.confirm_button_style(self)
{
	return {
		.fill = self.control,
		.hover = self.hover,
		.press = self.active,
		.accent = self.accent,
		.text = self.text,
		.accent_text = self.on_accent,
		.font = self.font,
		.text_size = self.base_text_size(),
		.height = 28.0,
		.pad_x = 14.0,
		.gap = 10.0,
		.radius = self.base_radius() + 2.0f,
	};
}

fn TreeStyle Theme.tree_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	return {
		.text = self.text,
		.selected = self.accent,
		.selected_text = self.on_accent,
		.hover = self.hover,
		.trailing = self.muted,
		.mark = self.muted,
		.row_height = 22.0,
		.text_size = self.base_text_size(),
		.padding = 8.0,
		.indent = 14.0,
		.radius = { r, r, r, r },
	};
}

fn TooltipStyle Theme.tooltip_style(self)
{
	return {
		.text = { .font = self.font, .size = self.base_text_size() - 1.0f, .color = self.text },
		.box = {
			.color = self.surface,
			.border_color = self.border,
			.border_width = 1.0,
			.border_radius = self.radii(),
		},
		.shadow = self.shadow,
		.shadow_blur = 8.0,
		.pad = { 8.0, 5.0 },
		.offset = { 14.0, 20.0 },
		.max_width = 380.0,
		.delay = 0.5,
		.still = 3.0,
	};
}

fn AreaStyle Theme.area_style(self)
{
	return {
		.strip_color = self.surface,
		.strip_border = self.border,
		.tab_active = self.active,
		.hover_color = self.hover,
		.text_color = self.text,
		.dim_color = self.muted,
		.splitter_color = self.border,
		.font = self.font,
		.text_size = self.base_text_size(),
		.tab_height = 24.0,
		.pad_x = 12.0,
		.splitter_px = 5.0,
		.min_pane = 100.0,
	};
}

fn StepsStyle Theme.steps_style(self)
{
	float r = self.base_radius() > 5.0f ? 5.0f : self.base_radius();
	return {
		.text = self.text,
		.dim = self.muted,
		.done = self.success,
		.attention = self.accent,
		.mark = self.on_accent,
		.hover = self.hover,
		.current = self.accent,
		.tip_fill = self.surface,
		.tip_border = self.border,
		.tip_text = self.text,
		.border_radius = { r, r, r, r },
		.font = self.font,
		.text_size = self.base_text_size() - 1.0f,
		.pad_x = 7.0,
		.icon = 11.0,
		.icon_gap = 5.0,
		.note_gap = 4.0,
		.chevron = 12.0,
		.height = 22.0,
	};
}

fn IconStripStyle Theme.icon_strip_style(self)
{
	float r = self.base_radius() > 5.0f ? 5.0f : self.base_radius();
	return {
		.fill = self.control,
		.hover = self.hover,
		.lit = self.accent,
		.ink = self.text,
		.lit_ink = self.on_accent,
		.disabled_ink = self.muted,
		.border_radius = self.radii(),
		.cell_radius = { r, r, r, r },
		.inset = 2.0,
		.cell = { 28.0, 22.0 },
	};
}

fn FileBrowserStyle Theme.file_browser_style(self)
{
	float r = self.base_radius() > 5.0f ? 5.0f : self.base_radius();
	Color stripe = self.text;
	stripe.w = 0.025f;
	return {
		.text = self.text,
		.directory = self.accent,
		.size = self.muted,
		.icon = self.muted,
		.hover = self.hover,
		.selected = self.accent,
		.selected_text = self.on_accent,
		.stripe = stripe,
		.row_height = 26.0,
		.text_size = self.base_text_size(),
		.padding = 8.0,
		.icon_size = 14.0,
		.radius = { r, r, r, r },
	};
}

fn TabsStyle Theme.tabs_style(self)
{
	return {
		.strip_color = self.surface,
		.strip_border = self.border,
		.tab_hover = self.hover,
		.tab_active = self.active,
		.indicator = self.accent,
		.text_color = self.text,
		.dim_color = self.muted,
		.font = self.font,
		.text_size = self.base_text_size(),
		.height = 30.0,
		.pad_x = 14.0,
		.indicator_height = 2.0,
	};
}

fn SplitPaneStyle Theme.split_pane_style(self)
{
	return {
		.splitter = self.border,
		.splitter_hover = self.hover,
		.splitter_drag = self.accent,
		.splitter_px = 5.0,
		.min_pane = 80.0,
	};
}

fn ProgressBarStyle Theme.progress_bar_style(self)
{
	Color ghost = self.accent;
	ghost.w = 0.35f;
	return {
		.track = self.control,
		.fill = self.accent,
		.fill_end = self.accent_hover,
		.ghost = ghost,
		.border = self.border,
		.text = self.on_accent,
		.border_radius = self.radii(),
		.border_width = 0.0,
		.font = self.font,
		.text_size = self.base_text_size() - 1.0f,
		.height = 18.0,
		.segment_gap = 3.0,
	};
}

fn RadialGaugeStyle Theme.radial_gauge_style(self)
{
	return {
		.track = self.control,
		.fill = self.accent,
		.text = self.text,
		.font = self.font,
		.text_size = self.base_text_size(),
		.diameter = 64.0,
		.thickness = 6.0,
	};
}

fn DragFloatStyle Theme.drag_float_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	Color fill = self.accent;
	fill.w = 0.22f;
	Color sel = self.accent;
	sel.w = 0.35f;
	return {
		.background = self.control,
		.hover = self.hover,
		.border = self.border,
		.border_focused = self.accent,
		.fill = fill,
		.text = self.text,
		.label_color = self.muted,
		.dim_color = self.muted,
		.selection = sel,
		.caret = self.text,
		.border_radius = { r, r, r, r },
		.border_width = 1.0,
		.font = self.font,
		.text_size = self.base_text_size(),
		.height = 24.0,
		.pad_x = 8.0,
		.accent_width = 3.0,
		.caret_width = 1.0,
	};
}

fn KeybindButtonStyle Theme.keybind_button_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	Color listening_bg = self.accent;
	listening_bg.w = 0.22f;
	return {
		.background = self.control,
		.hover = self.hover,
		.listening_bg = listening_bg,
		.border = self.border,
		.listening_border = self.accent,
		.text = self.text,
		.listening_text = self.accent,
		.empty_text = self.muted,
		.border_radius = { r, r, r, r },
		.border_width = 1.0,
		.font = self.font,
		.text_size = self.base_text_size(),
		.height = 26.0,
		.pad_x = 12.0,
		.min_width = 96.0,
	};
}

fn ColorPickerStyle Theme.color_picker_style(self)
{
	Color sel = self.accent;
	sel.w = 0.35f;
	return {
		.background = self.panel,
		.border = self.border,
		.border_focused = self.accent,
		.input_bg = self.surface,
		.text = self.text,
		.selection = sel,
		.caret = self.text,
		.checker_a = self.control,
		.checker_b = self.hover,
		.font = self.font,
		.text_size = self.base_text_size(),
		.sv_height = 140.0,
		.bar_height = 16.0,
		.input_height = 24.0,
		.gap = 8.0,
		.pad = 10.0,
		.width = 220.0,
		.border_radius = self.radii(),
		.border_width = 1.0,
	};
}

fn ToastStyle Theme.toast_style(self)
{
	Color bg = self.panel;
	bg.w = 0.96f;
	return {
		.background = bg,
		.border = self.border,
		.text = self.text,
		.muted = self.muted,
		.info = self.accent,
		.success = self.success,
		.warning = self.accent_hover,
		.error = self.danger,
		.shadow = self.shadow,
		.shadow_blur = 10.0,
		.border_radius = self.radii(),
		.font = self.font,
		.title_size = self.base_text_size(),
		.message_size = self.base_text_size() - 1.0f,
		.width = 300.0,
		.pad_x = 12.0,
		.pad_y = 9.0,
		.gap = 8.0,
		.accent_width = 4.0,
		.default_duration = 4.0,
	};
}

fn VirtualListStyle Theme.virtual_list_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	Color sel = self.accent;
	sel.w = 0.28f;
	Color alt = self.text;
	alt.w = 0.025f;
	Color thumb = self.text;
	thumb.w = 0.32f;
	Color thumb_hover = self.text;
	thumb_hover.w = 0.55f;
	return {
		.background = self.surface,
		.border = self.border,
		.row_hover = self.hover,
		.row_selected = sel,
		.row_alt = alt,
		.thumb = thumb,
		.thumb_hover = thumb_hover,
		.row_height = 24.0,
		.scrollbar_width = 8.0,
		.border_width = 1.0,
		.border_radius = { r, r, r, r },
	};
}

fn TableStyle Theme.table_style(self)
{
	float r = self.base_radius() > 4.0f ? 4.0f : self.base_radius();
	Color sel = self.accent;
	sel.w = 0.28f;
	Color odd = self.text;
	odd.w = 0.025f;
	Color grid = self.text;
	grid.w = 0.06f;
	Color thumb = self.text;
	thumb.w = 0.32f;
	Color thumb_hover = self.text;
	thumb_hover.w = 0.55f;
	return {
		.background = self.surface,
		.header_bg = self.control,
		.header_hover = self.hover,
		.header_text = self.text,
		.border = self.border,
		.grid_line = grid,
		.row_even = { 0.0, 0.0, 0.0, 0.0 },
		.row_odd = odd,
		.row_hover = self.hover,
		.row_selected = sel,
		.text = self.text,
		.selected_text = self.text,
		.sort_mark = self.accent,
		.thumb = thumb,
		.thumb_hover = thumb_hover,
		.font = self.font,
		.text_size = self.base_text_size(),
		.header_height = 28.0,
		.row_height = 24.0,
		.pad_x = 8.0,
		.scrollbar_width = 8.0,
		.border_width = 1.0,
		.border_radius = { r, r, r, r },
	};
}
