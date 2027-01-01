from __future__ import annotations

from dataclasses import asdict, dataclass, field
from typing import Any

START_TEXTURE = "res://assets/sprites/planet/earth-stylized-centered.png"
FINISH_TEXTURE = "res://assets/sprites/planet/marble-planet.png"
ASTEROID_TEXTURE = "res://assets/sprites/planet/obsidian-planet.png"
CATAPULT_TEXTURE = "res://assets/sprites/planet/machine-planet.png"
REPULSOR_TEXTURE = "res://assets/sprites/planet/amethyst-planet.png"
FRAGILE_TEXTURE = "res://assets/sprites/planet/ice-planet.png"
GIANT_TEXTURE = "res://assets/sprites/planet/monochrome-storm-planet.png"
LIGHT_TEXTURE = "res://assets/sprites/planet/pastel-gas-planet.png"
NEUTRAL_TEXTURES = (
    "res://assets/sprites/planet/mars-planet.png",
    "res://assets/sprites/planet/rose-desert-planet.png",
    "res://assets/sprites/planet/mineral-planet.png",
    "res://assets/sprites/planet/copper-patina-planet.png",
    "res://assets/sprites/planet/ocean-planet.png",
    "res://assets/sprites/planet/violet-gas-planet.png",
)

HERO_MIN_JUMP_TIME = 0.25
HERO_MAX_CHARGE_TIME = 2.05
HERO_MIN_JUMP_SPEED = 300.0
HERO_MAX_JUMP_SPEED = 900.0
HERO_CHARGE_EXPONENT = 1.3
HERO_TANGENTIAL_FACTOR = 0.45
HERO_TANGENTIAL_CAP = 260.0
HERO_SURFACE_CLEARANCE = 75.0
PHYSICS_STEP = 1.0 / 60.0
DEFAULT_MAP_PADDING = 350.0
MAX_VOID_FLIGHT_TIME = 3.0
MAX_APPROACH_FLIGHT_TIME = 8.0
MIN_APPROACH_SPEED = 20.0

VIEWPORT_WIDTH = 1920.0
VIEWPORT_HEIGHT = 1080.0
CAMERA_OVERVIEW_ZOOM = 0.70
CAMERA_CHARGE_ZOOM = 0.65
CAMERA_GROUND_WORLD_BIAS = 0.20
CAMERA_MAX_GROUND_WORLD_PULL = 140.0


@dataclass
class PlanetSpec:
    name: str
    x: float
    y: float
    radius: float = 145.0
    field_radius: float = 375.0
    gravity_strength: float = 1450.0
    angular_speed: float = 1.6
    reversal_rate: float = 0.0
    reversal_phase: float = 0.0
    crumble_time: float = 0.0
    respawn_time: float = 3.0
    is_repulsor: bool = False
    orbit_axis_a: tuple[float, float] = (0.0, 0.0)
    orbit_axis_b: tuple[float, float] = (0.0, 0.0)
    orbit_period: float = 0.0
    orbit_phase: float = 0.0
    launch_sector_boost: float = 1.0
    launch_sector_angle_deg: float = 0.0
    launch_sector_half_width_deg: float = 28.0
    visual_diameter: float = 0.0
    texture: str = ""
    role: str = ""
    block_id: str = ""

    def __post_init__(self) -> None:
        self.x = float(self.x)
        self.y = float(self.y)
        self.radius = float(self.radius)
        self.field_radius = float(self.field_radius)
        self.gravity_strength = float(self.gravity_strength)
        self.angular_speed = float(self.angular_speed)
        self.reversal_rate = float(self.reversal_rate)
        self.reversal_phase = float(self.reversal_phase)
        self.crumble_time = float(self.crumble_time)
        self.respawn_time = float(self.respawn_time)
        self.is_repulsor = bool(self.is_repulsor)
        self.orbit_axis_a = (float(self.orbit_axis_a[0]), float(self.orbit_axis_a[1]))
        self.orbit_axis_b = (float(self.orbit_axis_b[0]), float(self.orbit_axis_b[1]))
        self.orbit_period = float(self.orbit_period)
        self.orbit_phase = float(self.orbit_phase)
        self.launch_sector_boost = float(self.launch_sector_boost)
        self.launch_sector_angle_deg = float(self.launch_sector_angle_deg)
        self.launch_sector_half_width_deg = float(self.launch_sector_half_width_deg)
        if self.visual_diameter <= 0.0:
            self.visual_diameter = round(self.radius * 2.0 + 10.0, 1)

    @property
    def is_fragile(self) -> bool:
        return self.crumble_time > 0.0

    @property
    def is_moving(self) -> bool:
        return self.orbit_period > 0.0 and (
            abs(self.orbit_axis_a[0]) > 1e-6
            or abs(self.orbit_axis_a[1]) > 1e-6
            or abs(self.orbit_axis_b[0]) > 1e-6
            or abs(self.orbit_axis_b[1]) > 1e-6
        )

    @property
    def has_launch_sector(self) -> bool:
        return self.launch_sector_boost > 1.0

    @property
    def is_reversing(self) -> bool:
        return self.reversal_rate > 0.0

    @property
    def is_giant(self) -> bool:
        return (
            self.radius >= 230.0
            and self.gravity_strength >= 2000.0
            and abs(self.angular_speed) <= 0.75
            and not self.is_repulsor
        )

    @property
    def is_light(self) -> bool:
        return (
            self.gravity_strength <= 1000.0
            and not self.is_repulsor
            and not self.is_fragile
            and not self.is_moving
            and not self.has_launch_sector
        )

    def archetype(self, start_name: str = "Start", finish_name: str = "Finish") -> str:
        if self.name == start_name:
            return "start"
        if self.name == finish_name:
            return "finish"
        if self.is_moving:
            return "moving"
        if self.has_launch_sector:
            return "catapult"
        if self.is_repulsor:
            return "repulsor"
        if self.is_fragile:
            return "fragile"
        if self.is_giant:
            return "giant"
        if self.is_light:
            return "light"
        if self.is_reversing:
            return "pendulum"
        return "neutral"

    def resolve_texture(self, start_name: str, finish_name: str, neutral_index: int = 0) -> str:
        kind = self.archetype(start_name, finish_name)
        mapping = {
            "start": START_TEXTURE,
            "finish": FINISH_TEXTURE,
            "moving": ASTEROID_TEXTURE,
            "catapult": CATAPULT_TEXTURE,
            "repulsor": REPULSOR_TEXTURE,
            "fragile": FRAGILE_TEXTURE,
            "giant": GIANT_TEXTURE,
            "light": LIGHT_TEXTURE,
        }
        if kind in mapping:
            return mapping[kind]
        if self.texture in NEUTRAL_TEXTURES:
            return self.texture
        return NEUTRAL_TEXTURES[neutral_index % len(NEUTRAL_TEXTURES)]

    def to_dict(self) -> dict[str, Any]:
        data = asdict(self)
        data["orbit_axis_a"] = list(self.orbit_axis_a)
        data["orbit_axis_b"] = list(self.orbit_axis_b)
        return data

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> PlanetSpec:
        raw = dict(data)
        if "pos" in raw and ("x" not in raw or "y" not in raw):
            pos = raw.pop("pos")
            raw["x"] = pos[0]
            raw["y"] = pos[1]
        if "orbit_axis_a" in raw:
            raw["orbit_axis_a"] = tuple(raw["orbit_axis_a"])
        if "orbit_axis_b" in raw:
            raw["orbit_axis_b"] = tuple(raw["orbit_axis_b"])
        valid = {f.name for f in cls.__dataclass_fields__.values()}
        filtered = {k: v for k, v in raw.items() if k in valid}
        return cls(**filtered)


@dataclass
class LevelSpec:
    level_number: int = 1
    level_id: str = ""
    challenge_type: str = ""
    challenge_sector: int = 0
    unlock_lanterns: int = 0
    display_code: str = ""
    display_title: str = ""
    time_limit: float = 0.0
    seal_id: str = ""
    design_id: str = "L-LAB"
    name: str = "level_lab"
    start_planet: str = "Start"
    finish_planet: str = "Finish"
    lantern_planets: list[str] = field(default_factory=list)
    planets: list[PlanetSpec] = field(default_factory=list)
    map_padding: float = DEFAULT_MAP_PADDING
    background_sector_override: int = -1
    macro_shape: str = ""
    meta: dict[str, Any] = field(default_factory=dict)

    def planet_map(self) -> dict[str, PlanetSpec]:
        return {p.name: p for p in self.planets}

    def assign_archetype_textures(self) -> None:
        neutral_idx = 0
        for planet in self.planets:
            planet.texture = planet.resolve_texture(self.start_planet, self.finish_planet, neutral_idx)
            if planet.archetype(self.start_planet, self.finish_planet) == "neutral":
                neutral_idx += 1

    def validate(self) -> list[str]:
        errors: list[str] = []
        if not self.planets:
            return ["Level has no planets"]
        names = [p.name for p in self.planets]
        if len(names) != len(set(names)):
            errors.append("Duplicate planet names detected")
        pmap = self.planet_map()
        if self.start_planet not in pmap:
            errors.append(f"Missing start_planet '{self.start_planet}'")
        if self.finish_planet not in pmap:
            errors.append(f"Missing finish_planet '{self.finish_planet}'")
        if self.start_planet == self.finish_planet:
            errors.append("start_planet and finish_planet must differ")
        seen_lanterns: set[str] = set()
        for lname in self.lantern_planets:
            if lname not in pmap:
                errors.append(f"Unknown lantern planet '{lname}'")
            if lname in seen_lanterns:
                errors.append(f"Duplicate lantern planet '{lname}'")
            seen_lanterns.add(lname)
        for p in self.planets:
            if p.radius < 40.0 or p.radius > 450.0:
                errors.append(f"{p.name}: radius {p.radius} out of [40, 450]")
            if p.field_radius <= p.radius + 20.0:
                errors.append(f"{p.name}: field_radius {p.field_radius} must exceed radius+20")
            if p.gravity_strength < 100.0 or p.gravity_strength > 6000.0:
                errors.append(f"{p.name}: gravity_strength {p.gravity_strength} out of [100, 6000]")
            if p.is_repulsor and p.name in (self.start_planet, self.finish_planet):
                errors.append(f"{p.name}: start/finish cannot be repulsor")
        return errors

    def to_dict(self) -> dict[str, Any]:
        return {
            "level_number": self.level_number,
            "level_id": self.level_id,
            "challenge_type": self.challenge_type,
            "challenge_sector": self.challenge_sector,
            "unlock_lanterns": self.unlock_lanterns,
            "display_code": self.display_code,
            "display_title": self.display_title,
            "time_limit": self.time_limit,
            "seal_id": self.seal_id,
            "design_id": self.design_id,
            "name": self.name,
            "start_planet": self.start_planet,
            "finish_planet": self.finish_planet,
            "lantern_planets": list(self.lantern_planets),
            "map_padding": self.map_padding,
            "background_sector_override": self.background_sector_override,
            "macro_shape": self.macro_shape,
            "meta": dict(self.meta),
            "planets": [p.to_dict() for p in self.planets],
        }

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> LevelSpec:
        planets = [PlanetSpec.from_dict(p) for p in data.get("planets", [])]
        spec = cls(
            level_number=int(data.get("level_number", 1)),
            level_id=str(data.get("level_id", "")),
            challenge_type=str(data.get("challenge_type", "")),
            challenge_sector=int(data.get("challenge_sector", 0)),
            unlock_lanterns=int(data.get("unlock_lanterns", 0)),
            display_code=str(data.get("display_code", "")),
            display_title=str(data.get("display_title", "")),
            time_limit=float(data.get("time_limit", 0.0)),
            seal_id=str(data.get("seal_id", "")),
            design_id=str(data.get("design_id", "L-LAB")),
            name=str(data.get("name", "level_lab")),
            start_planet=str(data.get("start_planet", "Start")),
            finish_planet=str(data.get("finish_planet", "Finish")),
            lantern_planets=list(data.get("lantern_planets", [])),
            planets=planets,
            map_padding=float(data.get("map_padding", DEFAULT_MAP_PADDING)),
            background_sector_override=int(data.get("background_sector_override", -1)),
            macro_shape=str(data.get("macro_shape", "")),
            meta=dict(data.get("meta", {})),
        )
        spec.assign_archetype_textures()
        return spec


@dataclass
class EdgeWindow:
    source: str
    target: str
    best_charge_time: float
    best_charge_ratio: float
    best_angle_deg: float
    window_deg: float
    full_charge_window_deg: float
    partial_charge_window_deg: float
    flight_distance_px: float
    flight_time_s: float
    void_flight_ratio: float
    bend_deg: float
    orbit_phase_time: float = 0.0
    best_omega: float = 0.0
    sample_points: list[tuple[float, float]] = field(default_factory=list)

    @property
    def requires_partial_charge(self) -> bool:
        return self.partial_charge_window_deg >= 4.0 and self.full_charge_window_deg < 3.0

    def to_summary_dict(self) -> dict[str, Any]:
        return {
            "source": self.source,
            "target": self.target,
            "best_charge_time": round(self.best_charge_time, 3),
            "best_charge_ratio": round(self.best_charge_ratio, 3),
            "best_angle_deg": round(self.best_angle_deg, 1),
            "window_deg": round(self.window_deg, 1),
            "full_charge_window_deg": round(self.full_charge_window_deg, 1),
            "partial_charge_window_deg": round(self.partial_charge_window_deg, 1),
            "requires_partial_charge": self.requires_partial_charge,
            "flight_distance_px": round(self.flight_distance_px, 1),
            "flight_time_s": round(self.flight_time_s, 2),
            "void_flight_ratio": round(self.void_flight_ratio, 3),
            "bend_deg": round(self.bend_deg, 1),
            "orbit_phase_time": round(self.orbit_phase_time, 2),
        }
