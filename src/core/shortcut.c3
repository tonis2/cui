<*
 Global and scoped keyboard shortcuts mapped from chord strings or key +
 modifier pairs. Shortcuts run after the focused element declines a key press
 (unless `allow_in_text` is true), so `TextField` keeps ordinary typing while
 chords like `Ctrl+S` still reach the app.
*>
module cui;
import std::collections::list;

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
