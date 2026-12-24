# ForeverGamepadRebind (`addons/ForeverGamepadRebind/`)

> **Scope:** the ForeverGamepadRebind AddOn. The root [`AGENTS.md`](../../AGENTS.md) and [`addons/AGENTS.md`](../AGENTS.md) apply here and are not repeated.
>
> **Maintenance:** update this guide when a file, the default layout, a rule of Save or Apply, the override keybindings, the saved settings, a slash command or the Gamepad UI facts it rests on change; the user-facing description lives in the root [`README.md`](../../README.md).

The keyboard layout on the gamepad (FRV-227; label `forever-gamepad-rebind`, shortname FGR, `/fgr`): each row of a table gives the action a keyboard key runs a pad button or chord as its **second** keybinding. The API facts it rests on are in [`docs/forever-api-notes.md`](../../docs/forever-api-notes.md#gamepad-and-keybindings); none of them is verified in game yet.

## Files

| File | Holds |
| --- | --- |
| `JimsForeverAddOns.lua` | The shared file of every first-party AddOn (login line, `/jfa`, minimap button): an identical copy, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `Media/JimsForeverAddOns.tga` | The minimap button's icon (an orange J) that the shared file takes from this AddOn's folder when its copy runs: an identical copy in every first-party AddOn, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-file-jimsforeveraddonslua)) |
| `JimsForeverSettings.lua` | The shared settings code (settings per character, the page's header, Defaults, import and export): an identical copy, never edited here alone ([`addons/AGENTS.md`](../AGENTS.md#shared-settings-jimsforeversettingslua)) |
| `Locale.lua` | Every shown text (`ns.L`), the pad's button names (Xbox names) and the keyboard keys' |
| `Core.lua` | Pure logic, no game calls (tested in `tests/forevergamepadrebind/core_test.lua`): the default layout `ns.DEFAULT_ROWS`, chords (`ns.ParseChord`, `ns.BuildChord`, `ns.ChordLabel`, `ns.KeyLabel`), the pick list's groups (`ns.PICK_MODIFIERS`, `ns.PickLabel`), every chord a row can hold (`ns.CHORD_CHOICES`, `ns.IsChord`), the saved rows' cleanup, the plan of a Save (`ns.Plan`; `ns.ClearedRows` is the table of a character whose AddOn is off), whether the login tells of a table that is not in the keybindings (`ns.NeedsApply`), the overrides and blocked keys, the statuses |
| `SettingsList.lua` | Every setting declared once for the shared settings code (FRV-584): `enabled`, `override` and one `choice` per keyboard key of the table (`rows.<key>`), so the table is part of a character's set and of an export; the load (`ns.LoadSettings`), and Defaults, which leaves the table (`ns.AskDefaults`, `ns.OnGameDefaults`) |
| `ForeverGamepadRebind.lua` | Messages, saved data, the keybinding reader, Save, Apply and the removal (`ns.Save`, `ns.Apply`, `Write`), the chat line that offers Apply (`Offer`, `CheckAtLogin`), the override keybindings (`ns.RefreshOverrides`), `/fgr debug`'s monitor, events, slash commands, the key binding's name |
| `Window.lua` | The table's window `ForeverGamepadRebindFrame`: rows, pressing a chord on the pad, the pick list, Save, Revert, Reset to default layout |
| `SettingsPanel.lua` | `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Gamepad Rebind`: the shared header and, under it, the enable checkbox and the cards Binding table and Troubleshooting, built at login; the overview page's button opens the window, not the page |
| `Bindings.xml` | `FOREVERGAMEPADREBIND_TOGGLE` (show or hide the window), no key by default |

`tests/forevergamepadrebind/addon_test.lua` loads the whole AddOn over a faked keybinding store.

## Why the pad's keybindings did not fire

- With the Gamepad UI on (`InputDeviceInterfaceStyle` = `Enum.InputDeviceInterfaceType.Gamepad`), `Blizzard_Gamepad/Core.lua` activates the binding context `Enum.BindingContext.GamepadModeInGameCore`. Keybindings of an active context hide the normal ones of the same key (Blizzard's housing code reads the normal one with `C_KeyBindings.GetBindingByKey(key, Enum.BindingContext.None)` when its context does not want the key), and the context holds the Gamepad UI's own actions (`GAMEPADACTIONBUTTON1`-`8`, `GAMEPADLEFTMOD`, `GAMEPADRIGHTMOD`, `GAMEPADLEFTTARGETMODIFIER`, ...). So a second keybinding set in Options on X never reached the game
- The Gamepad UI's menus drive the pad with priority override keybindings on `UIParent` (`Blizzard_GamepadSharedUtility/InputBindingStack/`, `SetOverrideBinding(UIParent, true, ...)`), which win over the context: the AddOn uses the same tool
- The Gamepad UI names chords with LT as `SHIFT` and RT as `CTRL` (`GAMEPAD_MOD_LEFT`, `GAMEPAD_MOD_RIGHT` in `Blizzard_SharedXML/Shared/GamepadConstants.lua`): LT + X is `SHIFT-PAD3`

## Save

- The window edits a copy of the rows the playing character uses (`{ [keyboard key] = chord or "" }`); **Save** stores them and writes the plan into the keybinding set in use (`GetCurrentBindingSet()`), then `SaveBindings(GetCurrentBindingSet())`, so Options > Keybindings shows them
- **Nothing is ever overwritten** (`ns.Plan`): a row is written only when its chord runs nothing (`GetBindingAction(chord)` is `""`) and the action has at most one keybinding besides it (the keyboard key, which stays first: `SetBinding` adds a key after those the action has). Not written, red in the table: nothing bound to the keyboard key, the chord in another row too, the chord running another action, the action with two keybindings already. A chord that runs the action already is "bound" (green when this AddOn wrote it, orange when it was set in Options: the AddOn never removes that one)
- **Removing:** only keybindings this AddOn wrote (`written` in the saved settings, per keybinding set), and only while the chord still runs the action it wrote; one changed in Options since is forgotten, never touched. A cleared or moved row, and `/fgr off` (the plan of `ns.ClearedRows()`), remove that way; `/fgr on` writes the saved table again
- Every read and write names the normal keybindings' context, `Enum.BindingContext.None` (`GetBindingAction(key, false, None)`, `GetBindingKey(action, nil, None)`, `SetBinding(chord, action or nil, None)`): while the Gamepad UI's context is active, a call without one may answer the Gamepad UI's own action for a pad key (review round 2), and the plan, the overrides and the removal all rest on the normal ones
- Each write and removal is read back with `GetBindingAction` before it counts (an error line otherwise)
- **The right mouse button's row:** a keybinding cannot click a mouse button, so its chord (LT + X) runs Interact With Mouseover (`INTERACTMOUSEOVER`, `Blizzard_FrameXML/Bindings_Camelot.xml`: the unit under the cursor, else the soft target); no right click on the interface (a bag item is not used by it). When Interact With Mouseover has no key, the chord is its first keybinding
- **Combat:** `SetBinding`, `SaveBindings` and the override functions are never called in combat (`InCombatLockdown()`): Save stores the rows at once (a `/reload` during the fight loses no edit; the login then offers Apply, since nothing is written there) and writes the keybindings at `PLAYER_REGEN_ENABLED`, the window's state line saying so in orange; `/fgr on` / `off` and the overrides change then too
- No keybinding is written at login: the table reaches a keybinding set only by Save, `/fgr on` or Apply. Turning the AddOn off in the AddOn list leaves what it wrote in place (only `/fgr off` removes it)
- The AddOn changes no CVar

## Apply (a character's own table, FRV-584)

- The account keybindings are shared by every character that does not use Character Specific Keybindings. A character with settings of its own on them (`ns.AsksFirst()`) therefore writes nothing there by itself: its Save, `/fgr on`, `/fgr off` and the enable checkbox only store, and one chat line says how many keybindings would be bound and removed, with a clickable `[Apply]` (`|Haddon:ForeverGamepadRebind:apply|h`, through the `SetItemRef` callback). With All characters, or on the character's own keybindings, Save writes at once as before
- **Apply** (`ns.Apply`: the link, or the window's Save button, which reads Apply when there is nothing to save) writes the table of the playing character, or takes the AddOn's keybindings out while it is off for that character, by **Save's rules**: nothing overwritten, only its own removed, never in combat (it waits for the end). A Save or another table meanwhile cancels an Apply that waits: it was for the table before
- **What was written** is kept per keybinding set in `writtenRows`. At login, `LOGIN_DELAY` seconds after the first `PLAYER_ENTERING_WORLD` (the keybindings are loaded then), the line comes once when the character's table differs from it and writing would change something; without a record (nothing written since 1.2.0) only a character with its own settings is told. So with no character set the login is silent, also after a change in Options
- Another set in use, an import, Undo or a removed set (`ns.OnSetReplaced`) never writes: when the table changed, the line offers it, and the window's unsaved edits of the table before are dropped
- The override keybindings follow the character's own table at once: they are its own frame's, not saved, and only for rows whose chord runs its action in the keybindings already

## The override keybindings

- Owner: the AddOn's frame `ForeverGamepadRebindOwner`; `ClearOverrideBindings(owner)` then `SetOverrideBinding(owner, true, chord, action)` for every row whose chord runs its action in the normal keybindings, so the table wins over the Gamepad UI's context
- **Blocked keys:** with the Gamepad UI on, the triggers' keys (`PADLTRIGGER` and `PADRTRIGGER`, alone and with the other modifier held, `ns.TRIGGER_KEYS`) click the do-nothing button `ForeverGamepadRebindBlocker` while a bound chord holds that trigger, so LT and RT do not switch the Gamepad UI's action sets. LB and RB are rows of the table themselves
- **Gamepad menus:** while the Gamepad UI's binding stack holds more than its core set (a window it navigates), all overrides are cleared, so the pad works the menu; they come back when it closes. A check every 0.5 s (`C_Timer.NewTicker`) is the safety net; in combat the change waits for its end. Which stack answers is found by feature, never by the build number (FRV-745):
  - Client 1.60.1: `GamepadSharedUtility.InputBindingManager:IsOnlyCoreBindingSetActive()`, with post-hooks on the manager's `AddBindingSet`, `RemoveSet`, `ClearBindings` and `AssumeCoreBindingsAreUsable` (`hooksecurefunc`, nothing replaced)
  - Client 1.60.2, where that manager is gone: `IsOnlyCoreBindingSetActive()` of the module `import("Blizzard_GamepadInputStack")` (in the `.toc`'s `OptionalDeps`; no global holds it), with its `RegisterCoreBindingsActiveCallback`. `import` is called only when the old manager is missing
  - Neither (whether the client gives `import` to AddOns is not known): a window in the Gamepad UI's list while the UI has the focus, `GamepadMode.FrameControlsManager:GetShownFrameCount()` above 0 and its `isUIFocused` true (read only), seen by the check. The count alone is not enough: windows left open after the player took the pad back to the game stay in the list. `/fgr debug` names the source that answered
- **Open on 1.60.2:** whether the client still reports LT as `SHIFT` and RT as `CTRL`. The Gamepad UI no longer uses such chords, and Blizzard's notes warn AddOns that rely on them; if it does not, no chord of the table fires. Seen only in game: `/fgr debug`, then LT + X must print "LT + X"
- Set again (only when the set changed, compared as one signature text, so `UPDATE_BINDINGS` from its own calls ends there) at `PLAYER_LOGIN`, `PLAYER_ENTERING_WORLD`, `BINDINGS_LOADED`, `UPDATE_BINDINGS`, `INPUT_DEVICE_INTERFACE_TRANSITION`, after Save and option changes
- One switch, `override` ("Take priority over the Gamepad UI"): off sets no override and blocks no trigger (the rows are then plain keybindings, which fire only without the Gamepad UI). Until 1.1.7 the blocking had a switch of its own (`block`), which did nothing with `override` off

## The window

- `BasicFrameTemplateWithInset`, strata `HIGH`, movable (its place saved), closes with Escape (`UISpecialFrames`); not keyboard-enabled, so the game stays playable while it is open
- Columns: keyboard key, the action it runs now (`GetBindingName`; the icon of an action bar slot, `C_ActionBar.GetActionTexture` of the button's `action`, read only), the gamepad cell `ForeverGamepadRebindFrameChord<n>` with its clear button `...Clear<n>`, the status (full text in its tooltip)
- **Pressing a chord:** a click on a cell sets `EnableGamePadButton(true)` on the window (Blizzard's binding buttons do the same, `Blizzard_SharedXML/CustomBindingButtonMixin.lua`) until a pad button comes in `OnGamePadButtonDown` (a trigger only marks itself held; LT held = `SHIFT`, RT = `CTRL`, also read from `IsShiftKeyDown` / `IsControlKeyDown`), a second click, the window hiding or 10 s pass. **Right-click** on a cell: the pick list (`MenuUtil.CreateContextMenu`): the buttons alone, with LT, with RT, with LT + RT, or none
- Save (`...Save`; Apply when a character's own table is saved and not in the account keybindings), Revert (`...Revert`) drops the edits, Reset to default layout (`...Reset`) puts `ns.DEFAULT_ROWS` into the edits (Save writes it); the state line names unsaved edits, a Save waiting for the end of combat, the AddOn off, a gamepad menu holding the pad, and the keybinding set Save writes into

## `/fgr debug`

Prints the state once (interface style, the context, the gamepad, the keybinding set, the overrides and blocked keys and why none, whose settings are in use and whether their table is the one written last, the CVars `InputDeviceInterfaceStyle`, `GamePadEnable`, `GamePadEmulateShift`, `GamePadEmulateCtrl`, `GamePadEmulateAlt`, `GamePadCursorLeftClick`, `GamePadCursorRightClick` (read only, "missing" when the client has none), the context's keys of the Gamepad UI's trigger and shoulder actions, the table's counts), then every pad button that goes down until it is typed again: the chord with the modifiers held and what it runs with the overrides, in the normal keybindings and in the Gamepad UI's context. It reads `C_GamePad.GetDeviceMappedState()` from `OnUpdate`, so it takes no input from the game (`ButtonIndexToBinding` is called 0 based, like Blizzard's `StickIndexToConfigName`)

## Saved settings

- `ForeverGamepadRebindSettings` (account) is the set of All characters: `enabled`, `override` (booleans, default true), `rows` (`{ [keyboard key] = chord or "" }`, every key of the table; a broken chord takes its default); `characters` holds the characters' own sets of the same settings, by the shared code. `block` of 1.1.7 is dropped at load
- Beside them, one for the account and in no set or export: `written` (`{ account = { [chord] = action }, ["char:Name-Realm"] = {...} }`; an empty set is left out), `writtenRows` (the table written last, per keybinding set in the same way; every row `""` after a removal), `window` (`point`, `relPoint`, `x`, `y`); cleaned at load
- Defaults (the page's button and the game's own) resets `override`, never the rows nor `enabled`; its question and tooltip say that the table stays and name "Reset to default layout"
