<*
 Global and scoped keyboard shortcuts mapped from chord strings or key +
 modifier pairs. Shortcuts run after the focused element declines a key press
 (unless `allow_in_text` is true), so `TextField` keeps ordinary typing while
 chords like `Ctrl+S` still reach the app.
*>
module cui;
import std::collections::list;
import std::math;

<*
 Callback invoked when a bound shortcut matches.
*>
alias OnShortcut = fn void(Ui* ui);

<*
 One registered keyboard shortcut binding.
*>
struct Shortcut
{
	Key key;
	Modifiers mods;
	OnShortcut action;
	Element* scope; // null = global; non-null = active only while focus is inside `scope`
	bool allow_in_text; // fire even if the focused widget consumed the key press
}

<*
 Exact equality across all four modifier flags.

 @param other : `Modifiers to compare against.`
 @return `True when shift, ctrl, alt, and super all match.`
*>
fn bool Modifiers.equals(self, Modifiers other)
{
	return self.shift == other.shift
		&& self.ctrl == other.ctrl
		&& self.alt == other.alt
		&& self.super == other.super;
}

<*
 Parses a chord such as `"ctrl+s"` or `"ctrl+shift+z"` and registers it.

 @param chord : `Plus-separated modifier names and one main key name.`
 @param action : `Callback to run when the chord triggers.`
 @param scope : `Optional subtree root that must hold focus (null = global).`
 @param allow_in_text : `True to fire even when a widget consumed the key.`
 @require action != null : `Shortcut action must not be null.`
 @return? UNKNOWN_KEY : `Empty chord, unknown key name, or missing main key.`
*>
fn void? Ui.bind_shortcut(&self, String chord, OnShortcut action, Element* scope = null, bool allow_in_text = false)
{
	Key[8] parsed;
	Key[] keys = keys_from_chord(chord, parsed[..])!;
	if (keys.len == 0) return UNKNOWN_KEY~;

	Modifiers mods;
	Key main_key = Key.EMPTY;
	foreach (k : keys)
	{
		switch (k)
		{
			case LEFT_SHIFT:
			case RIGHT_SHIFT:
				mods.shift = true;
			case LEFT_CTRL:
			case RIGHT_CTRL:
				mods.ctrl = true;
			case LEFT_ALT:
			case RIGHT_ALT:
				mods.alt = true;
			case LEFT_SUPER:
			case RIGHT_SUPER:
				mods.super = true;
			default:
				main_key = k;
		}
	}
	if (main_key == Key.EMPTY) return UNKNOWN_KEY~;
	self.bind_key(main_key, mods, action, scope, allow_in_text);
}

<*
 Registers a shortcut directly from a `Key` and `Modifiers`.

 @param key : `Main key code.`
 @param mods : `Exact modifier flags required.`
 @param action : `Callback to run when triggered.`
 @param scope : `Optional subtree root that must hold focus (null = global).`
 @param allow_in_text : `True to fire even when a widget consumed the key.`
 @require action != null : `Shortcut action must not be null.`
*>
fn void Ui.bind_key(&self, Key key, Modifiers mods, OnShortcut action, Element* scope = null, bool allow_in_text = false)
{
	self.shortcuts.push(
		{
			.key = key,
			.mods = mods,
			.action = action,
			.scope = scope,
			.allow_in_text = allow_in_text,
		}
	);
}

<*
 Removes shortcuts bound to `scope`, or clears all shortcuts when `scope` is null.

 @param scope : `Scope element to unbind, or null to clear everything.`
*>
fn void Ui.unbind_shortcuts(&self, Element* scope = null)
{
	if (scope == null)
	{
		self.shortcuts.clear();
		return;
	}
	for (sz i = self.shortcuts.len() - 1; i >= 0; i--)
	{
		if (self.shortcuts[i].scope == scope) self.shortcuts.remove_at(i);
	}
}

<*
 Dispatches the newest matching shortcut for a key-down edge.

 @param key : `The pressed key.`
 @param mods : `Modifiers held on this frame.`
 @param already_consumed : `True if focused widgets or Tab traversal already handled the press.`
 @return `True when a shortcut fired.`
*>
fn bool Ui.dispatch_shortcut(&self, Key key, Modifiers mods, bool already_consumed)
{
	foreach_r (shortcut : self.shortcuts)
	{
		if (shortcut.key != key || !shortcut.mods.equals(mods)) continue;
		if (already_consumed && !shortcut.allow_in_text) continue;
		if (shortcut.scope != null)
		{
			Element* scope = shortcut.scope;
			if (scope.hidden || scope.is_disabled() || self.focused == null || !scope.holds(self.focused))
			{
				continue;
			}
		}
		shortcut.action(self);
		return true;
	}
	return false;
}

<*
 Whether `key` is a left/right modifier key.

 @param key : `Key identifier to inspect.`
 @return `True for Shift, Ctrl, Alt, or Super keys.`
*>
fn bool is_modifier_key(Key key)
{
	switch (key)
	{
		case LEFT_SHIFT:
		case RIGHT_SHIFT:
		case LEFT_CTRL:
		case RIGHT_CTRL:
		case LEFT_ALT:
		case RIGHT_ALT:
		case LEFT_SUPER:
		case RIGHT_SUPER:
			return true;
		default:
			return false;
	}
}

<*
 Short human-readable label for a key identifier.

 @param key : `Key identifier to format.`
 @return `Static label string; empty for Key.EMPTY.`
*>
fn String key_name(Key key)
{
	switch (key)
	{
		case EMPTY: return "";
		case A: return "A";
		case B: return "B";
		case C: return "C";
		case D: return "D";
		case E: return "E";
		case F: return "F";
		case G: return "G";
		case H: return "H";
		case I: return "I";
		case J: return "J";
		case K: return "K";
		case L: return "L";
		case M: return "M";
		case N: return "N";
		case O: return "O";
		case P: return "P";
		case Q: return "Q";
		case R: return "R";
		case S: return "S";
		case T: return "T";
		case U: return "U";
		case V: return "V";
		case W: return "W";
		case X: return "X";
		case Y: return "Y";
		case Z: return "Z";
		case KEY_0: return "0";
		case KEY_1: return "1";
		case KEY_2: return "2";
		case KEY_3: return "3";
		case KEY_4: return "4";
		case KEY_5: return "5";
		case KEY_6: return "6";
		case KEY_7: return "7";
		case KEY_8: return "8";
		case KEY_9: return "9";
		case ESCAPE: return "Esc";
		case RETURN: return "Enter";
		case SPACE: return "Space";
		case DELETE: return "Del";
		case TAB: return "Tab";
		case BACKSPACE: return "Backspace";
		case INSERT: return "Ins";
		case CAPS_LOCK: return "CapsLock";
		case LEFT_SHIFT: return "LShift";
		case RIGHT_SHIFT: return "RShift";
		case LEFT_CTRL: return "LCtrl";
		case RIGHT_CTRL: return "RCtrl";
		case LEFT_ALT: return "LAlt";
		case RIGHT_ALT: return "RAlt";
		case LEFT_SUPER: return "LSuper";
		case RIGHT_SUPER: return "RSuper";
		case MENU: return "Menu";
		case LEFT_ARROW: return "Left";
		case RIGHT_ARROW: return "Right";
		case UP_ARROW: return "Up";
		case DOWN_ARROW: return "Down";
		case NUMLOCK: return "NumLock";
		case NUM_0: return "Num 0";
		case NUM_1: return "Num 1";
		case NUM_2: return "Num 2";
		case NUM_3: return "Num 3";
		case NUM_4: return "Num 4";
		case NUM_5: return "Num 5";
		case NUM_6: return "Num 6";
		case NUM_7: return "Num 7";
		case NUM_8: return "Num 8";
		case NUM_9: return "Num 9";
		case KP_RETURN: return "Num Enter";
		case KP_ADD: return "Num +";
		case KP_SUBTRACT: return "Num -";
		case KP_MULTIPLY: return "Num *";
		case KP_DIVIDE: return "Num /";
		case KP_DECIMAL: return "Num .";
		case F1: return "F1";
		case F2: return "F2";
		case F3: return "F3";
		case F4: return "F4";
		case F5: return "F5";
		case F6: return "F6";
		case F7: return "F7";
		case F8: return "F8";
		case F9: return "F9";
		case F10: return "F10";
		case F11: return "F11";
		case F12: return "F12";
		case F13: return "F13";
		case F14: return "F14";
		case F15: return "F15";
		case F16: return "F16";
		case F17: return "F17";
		case F18: return "F18";
		case F19: return "F19";
		case HOME: return "Home";
		case END: return "End";
		case PAGE_UP: return "PgUp";
		case PAGE_DOWN: return "PgDn";
		case MINUS: return "-";
		case EQUALS: return "=";
		case LEFT_BRACKET: return "[";
		case RIGHT_BRACKET: return "]";
		case BACKSLASH: return "\\";
		case SEMICOLON: return ";";
		case APOSTROPHE: return "'";
		case GRAVE: return "`";
		case COMMA: return ",";
		case PERIOD: return ".";
		case SLASH: return "/";
		case SCROLL_LOCK: return "ScrollLock";
		case PAUSE: return "Pause";
		case PRINT_SCREEN: return "PrtSc";
		default: return "Key";
	}
}

fn void append_buf(char[] buf, usz* len, String text) @local
{
	if (*len >= buf.len || text.len == 0) return;
	sz n = math::min((sz)text.len, (sz)(buf.len - *len));
	mem::copy(&buf[*len], text.ptr, n);
	*len += (usz)n;
}

<*
 Formats a key binding chord into `buf` without allocating.

 @param key : `Bound key, or Key.EMPTY when unbound.`
 @param mods : `Modifier flags shown before non-modifier keys.`
 @param [out] buf : `Destination buffer.`
 @param empty_label : `Returned when key == Key.EMPTY.`
 @return `Slice of buf containing the formatted chord, or empty_label.`
*>
fn String format_chord(Key key, Modifiers mods, char[] buf, String empty_label = "Unbound")
{
	if (key == Key.EMPTY) return empty_label;
	usz n = 0;
	if (!is_modifier_key(key))
	{
		if (mods.ctrl) append_buf(buf, &n, "Ctrl+");
		if (mods.shift) append_buf(buf, &n, "Shift+");
		if (mods.alt) append_buf(buf, &n, "Alt+");
		if (mods.super) append_buf(buf, &n, "Super+");
	}
	append_buf(buf, &n, key_name(key));
	return (String)buf[:n];
}
