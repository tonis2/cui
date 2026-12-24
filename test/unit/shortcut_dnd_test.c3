// Global/scoped keyboard shortcuts and drag-and-drop protocol tests.
module cui_tests::shortcut_dnd;
import cui;
import cui_tests;
import std::core::test;
import std::math;

int g_save_hits @local;
int g_undo_hits @local;
int g_scope_hits @local;
int g_always_hits @local;

fn void on_save(Ui* ui) @local => g_save_hits++;
fn void on_undo(Ui* ui) @local => g_undo_hits++;
fn void on_scope(Ui* ui) @local => g_scope_hits++;
fn void on_always(Ui* ui) @local => g_always_hits++;

struct DropRecord
{
	int overs;
	int drops;
	bool was_target_on_drop;
	usz last_tag;
	int last_code;
}

struct DropZone (Widget)
{
	Vec2 size;
	String accept_kind;
	DropRecord* rec;
}

fn Vec2 DropZone.layout(&self, Element* elem, Constraints c) @dynamic => c.constrain(self.size);

fn bool DropZone.on_drag_over(&self, Element* elem, DragPayload* payload, Vec2 pos) @dynamic
{
	if (self.rec) self.rec.overs++;
	return payload.kind == self.accept_kind;
}

fn bool DropZone.on_drop(&self, Element* elem, DragPayload* payload, Vec2 pos) @dynamic
{
	if (self.rec)
	{
		self.rec.drops++;
		self.rec.was_target_on_drop = elem.is_drop_target();
		self.rec.last_tag = payload.tag;
		if (try int* p = payload.data_as(int)) self.rec.last_code = *p;
	}
	return true;
}

fn void shortcut_chords_exact_mods_text_suppression_and_scopes() @test
{
	g_save_hits = 0;
	g_undo_hits = 0;
	g_scope_hits = 0;
	g_always_hits = 0;

	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	test::@error(ui.bind_shortcut("not_a_key", &on_save), cui::UNKNOWN_KEY);
	test::@error(ui.bind_shortcut("ctrl+shift", &on_save), cui::UNKNOWN_KEY);

	ui.bind_shortcut("ctrl+s", &on_save)!!;
	ui.bind_shortcut("ctrl+shift+z", &on_undo)!!;

	Element* field = ui.@node((TextField) { .width = 120 });
	Element* panel = ui.@node((Column) { }, ui.@node((Button) { .size = { 80, 24 } }).with_id("scoped_btn"));
	ui.build(ui.@node((Row) { .gap = 10 }, field, panel));
	ui.flush();

	Element* scoped_btn = ui.find_id("scoped_btn")!!;
	ui.bind_shortcut("k", &on_scope, scope: panel)!!;
	ui.bind_shortcut("ctrl+k", &on_always, allow_in_text: true)!!;

	// Exact modifier match: Ctrl+Shift+S must NOT trigger Ctrl+S.
	ui.press_keys({ Key.LEFT_CTRL, Key.LEFT_SHIFT, Key.S });
	test::eq(g_save_hits, 0);

	ui.synth({ .keys_down = { Key.LEFT_CTRL, Key.S } });
	test::eq(g_save_hits, 1);
	test::@check(ui.key_taken(Key.S));
	ui.synth({ .keys_down = { } });

	ui.press_keys({ Key.LEFT_CTRL, Key.LEFT_SHIFT, Key.Z });
	test::eq(g_undo_hits, 1);

	// Scoped shortcut ignored when focus is outside panel.
	field.request_focus();
	ui.press_keys({ Key.K });
	test::eq(g_scope_hits, 0);

	// allow_in_text fires even though TextField consumes the key press.
	ui.press_keys({ Key.LEFT_CTRL, Key.K });
	test::eq(g_always_hits, 1);

	// Scoped shortcut fires when focus is inside panel.
	scoped_btn.request_focus();
	ui.press_keys({ Key.K });
	test::eq(g_scope_hits, 1);

	// Unmounting the scope cleans up its shortcut binding.
	ui.unmount(panel);
	ui.flush();
	test::eq(ui.shortcuts.len(), 3);
}

fn void drag_and_drop_accept_drop_ghost_and_escape_cancel() @test
{
	Ui* ui = cui::new_ui({ 400.0, 200.0 });
	defer ui.free();

	DropRecord good_rec;
	DropRecord bad_rec;
	int payload_code = 77;

	Element* bad_zone  = ui.@node((DropZone) { .size = { 100, 80 }, .accept_kind = "other", .rec = &bad_rec });
	Element* good_zone = ui.@node((DropZone) { .size = { 100, 80 }, .accept_kind = "asset", .rec = &good_rec });
	ui.build(ui.@node((Row) { .gap = 20 }, bad_zone, good_zone));
	ui.flush();
	sz base_drawings = ui.canvas.drawings.len();

	// Start drag with left button held.
	ui.synth({ .mouse = { 20, 20 }, .buttons = { true, false, false } });
	ui.begin_drag(
		{
			.kind = "asset",
			.tag = 5,
			.data = &payload_code,
			.label = "hero.glb",
		},
		MouseButton.LEFT
	);
	test::@check(ui.is_dragging());
	ui.flush();
	// Ghost shadow + rect emitted on top (no font loaded in this test).
	test::eq(ui.canvas.drawings.len(), base_drawings + 2);

	// Hovering incompatible zone does not accept.
	ui.synth({ .mouse = { 30, 30 }, .buttons = { true, false, false } });
	test::@check(!bad_zone.is_drop_target());
	test::eq(ui.cursor, Cursor.ARROW);

	// Moving over compatible zone accepts and highlights it.
	ui.synth({ .mouse = { 140, 30 }, .buttons = { true, false, false } });
	test::@check(good_zone.is_drop_target());
	test::eq(ui.cursor, Cursor.CLOSED_HAND);

	// Releasing delivers on_drop with typed data and clears drag state.
	ui.synth({ .mouse = { 140, 30 } });
	test::@check(!ui.is_dragging());
	test::eq(good_rec.drops, 1);
	test::@check(good_rec.was_target_on_drop);
	test::eq(good_rec.last_tag, (usz)5);
	test::eq(good_rec.last_code, 77);
	test::eq(bad_rec.drops, 0);

	// Escape cancels an active drag without calling on_drop.
	ui.synth({ .mouse = { 140, 30 }, .buttons = { true, false, false } });
	ui.begin_drag({ .kind = "asset", .tag = 9, .label = "cancel.glb" }, MouseButton.LEFT);
	ui.synth({ .mouse = { 140, 30 }, .buttons = { true, false, false } });
	ui.synth({ .mouse = { 140, 30 }, .buttons = { true, false, false }, .keys_down = { Key.ESCAPE } });
	test::@check(!ui.is_dragging());
	ui.synth({ .mouse = { 140, 30 } });
	test::eq(good_rec.drops, 1);
}
