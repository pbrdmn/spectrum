class_name ThemeKit
## Single source of UI colour truth (v0.9.0): the interface borrows the
## curated palette's cool neutrals and zenith-cyan accent so menus, HUD
## and results read as one designed station system — not template grey.

const ACCENT := Color("#3cb8cc")        # palette "zenith": ONLINE, highlights
const BG := Color(0.035, 0.038, 0.055)  # page backdrop (cold near-black)
const PANEL := Color(0.075, 0.085, 0.115, 0.92)  # popups / panels
const PANEL_SOLID := Color(0.075, 0.085, 0.115, 1.0)  # opaque menu modals
const PANEL_SOFT := Color(0.075, 0.085, 0.115, 0.55)  # HUD overlays
const SLAB := Color(0.22, 0.23, 0.26)   # SOLO button: deliberately plain
const TEXT := Color(0.93, 0.94, 0.965)
const TEXT_DIM := Color(0.66, 0.68, 0.74)

## Legibility helper for PLAYER colours used as small text/chips: dark
## swatches (navy "midnight", teal "abyss"...) would vanish on dark
## panels, so they get lightened toward white for RENDERING ONLY.
## Splat tints and prop paints keep the pure swatch — gameplay truth.
static func readable(color: Color) -> Color:
	var luma := 0.299 * color.r + 0.587 * color.g + 0.114 * color.b
	if luma >= 0.45:
		return color
	return color.lerp(Color(1.0, 1.0, 1.0), 0.55)

## Text ink for a filled colour band (local-player scoreboard row):
## dark ink on light bands, near-white on dark ones.
static func contrast_ink(bg: Color) -> Color:
	var luma := 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b
	return Color(0.05, 0.08, 0.1) if luma >= 0.5 \
		else Color(0.95, 0.96, 0.98)

## Shared custom checkbox icons (visible empty box + accent check) used by
## both the menu settings screen and the in-game settings overlay.
static var _checkbox_icon_cache := {}

static func checkbox_icon(ink: Color, checked: bool) -> ImageTexture:
	var key := "%s_%s" % [ink.to_html(), checked]
	if _checkbox_icon_cache.has(key):
		return _checkbox_icon_cache[key]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			if x < 2 or x >= 14 or y < 2 or y >= 14:
				img.set_pixel(x, y, ink)
	if checked:
		for t in 4:
			img.set_pixel(4 + t, 8 + t, ink)
			img.set_pixel(4 + t, 9 + t, ink)
		for t in 8:
			img.set_pixel(7 + t, 11 - t, ink)
			img.set_pixel(7 + t, 10 - t, ink)
	var tex := ImageTexture.create_from_image(img)
	_checkbox_icon_cache[key] = tex
	return tex

static func style_checkbox(cb: CheckBox,
		unchecked_ink := Color(0.80, 0.83, 0.89),
		checked_ink := ACCENT) -> void:
	cb.add_theme_icon_override("checked", checkbox_icon(checked_ink, true))
	cb.add_theme_icon_override("unchecked", checkbox_icon(unchecked_ink, false))
	cb.add_theme_icon_override("checked_disabled",
		checkbox_icon(checked_ink, true))
	cb.add_theme_icon_override("unchecked_disabled",
		checkbox_icon(unchecked_ink, false))
	for fc in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color"]:
		cb.add_theme_color_override(fc, TEXT)
