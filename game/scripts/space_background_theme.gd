class_name SpaceBackgroundTheme
extends RefCounted

var sector_name: String
var base_color: Color
var gradient_color: Color
var star_color: Color
var nebula_primary: Color
var nebula_secondary: Color
var planet_tint: Color
var silhouette_tint: Color
var nav_accent: Color
var dust_color: Color

const SECTORS := [
	{
		"name": "Орбитальный сектор",
		"base": "071525",
		"gradient": "0d2238",
		"star": "8cc0e6",
		"nebula_primary": "1a3d5c",
		"nebula_secondary": "2b6b84",
		"planet": "16334d",
		"silhouette": "142c42",
		"nav": "78dce8",
		"dust": "9ad6eb",
	},
	{
		"name": "Аметистовый дрейф",
		"base": "0c0e24",
		"gradient": "181738",
		"star": "b5b8eb",
		"nebula_primary": "2e2454",
		"nebula_secondary": "3e3570",
		"planet": "231d45",
		"silhouette": "1d193b",
		"nav": "a995f5",
		"dust": "c4baf5",
	},
	{
		"name": "Глубокий бирюзовый",
		"base": "06171e",
		"gradient": "0c2830",
		"star": "8cd8d2",
		"nebula_primary": "123c42",
		"nebula_secondary": "1f595e",
		"planet": "103238",
		"silhouette": "0f2a30",
		"nav": "6cd4c4",
		"dust": "9ae6dc",
	},
	{
		"name": "Пыльный горизонт",
		"base": "14101d",
		"gradient": "241a2e",
		"star": "d1bfd4",
		"nebula_primary": "3b2838",
		"nebula_secondary": "4a3b45",
		"planet": "2e2030",
		"silhouette": "261c29",
		"nav": "cfa4b8",
		"dust": "dec4d0",
	},
]


static func for_level(level_number: int, sector_override: int = -1) -> SpaceBackgroundTheme:
	var safe_level := maxi(level_number, 1)
	var sector_index := posmod(sector_override, SECTORS.size()) if sector_override >= 0 else int((safe_level - 1) / 5.0) % SECTORS.size()
	var data: Dictionary = SECTORS[sector_index]
	var slot := (safe_level - 1) % 5
	var offset := float(slot - 2)
	var hue_shift := offset * 0.009
	var val_shift := offset * 0.012

	var theme := SpaceBackgroundTheme.new()
	theme.sector_name = data["name"]
	theme.base_color = Color(data["base"])
	theme.gradient_color = _shift_color(Color(data["gradient"]), hue_shift, val_shift)
	theme.star_color = Color(data["star"])
	theme.nebula_primary = _shift_color(Color(data["nebula_primary"]), hue_shift, val_shift)
	theme.nebula_secondary = _shift_color(Color(data["nebula_secondary"]), -hue_shift, val_shift)
	theme.planet_tint = _shift_color(Color(data["planet"]), hue_shift * 0.5, val_shift * 0.5)
	theme.silhouette_tint = Color(data["silhouette"])
	theme.nav_accent = Color(data["nav"])
	theme.dust_color = Color(data["dust"])
	return theme


static func _shift_color(color: Color, hue_delta: float, val_delta: float) -> Color:
	var h := wrapf(color.h + hue_delta, 0.0, 1.0)
	var v := clampf(color.v + val_delta, 0.0, 1.0)
	return Color.from_hsv(h, color.s, v, color.a)
