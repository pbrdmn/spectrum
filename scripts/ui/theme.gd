class_name ThemeKit
## Single source of UI colour truth (v0.9.0): the interface borrows the
## curated palette's cool neutrals and zenith-cyan accent so menus, HUD
## and results read as one designed station system — not template grey.

const ACCENT := Color("#7be1f6")        # palette "zenith": ONLINE, highlights
const BG := Color(0.035, 0.038, 0.055)  # page backdrop (cold near-black)
const PANEL := Color(0.075, 0.085, 0.115, 0.92)  # popups / panels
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