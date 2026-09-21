extends SceneTree

const SCRIPTS := [
	"res://scripts/campaign/campaign_scene.gd",
	"res://scripts/campaign/auto_resolve.gd",
	"res://scripts/menu/main_menu.gd",
	"res://scripts/menu/skill_tree.gd",
	"res://scripts/menu/mission_select.gd",
	"res://scripts/battle/battle_scene.gd",
	"res://scripts/battle/battle_hud.gd",
	"res://scripts/battle/unit.gd",
	"res://scripts/battle/battle_map.gd",
	"res://scripts/battle/combat.gd",
	"res://scripts/battle/enemy_ai.gd",
	"res://scripts/battle/weather_overlay.gd",
	"res://scripts/battle/weather.gd",
	"res://scripts/battle/fog.gd",
	"res://scripts/battle/pathfinder.gd",
	"res://scripts/battle/effects.gd",
	"res://scripts/battle/battle_camera.gd",
	"res://scripts/demo/grand_battlefield_3d.gd",
	"res://scripts/demo/regiment_battle.gd",
	"res://scripts/demo/regiment_overlay.gd",
	"res://scripts/demo/sector_command_ai.gd",
	"res://scripts/demo/sector_economy.gd",
	"res://scripts/demo/tactical_formation.gd",
	"res://scripts/demo/physical_cover.gd",
	"res://scripts/demo/unit_possession_3d.gd",
	"res://scripts/demo/holographic_map_3d.gd",
	"res://scripts/demo/unit_model_catalog.gd",
	"res://scripts/demo/battle_effects_3d.gd",
	"res://scripts/demo/arsenal_showcase.gd",
	"res://scripts/demo/battlefield_camera_3d.gd",
	"res://scripts/demo/tank_model_3d.gd",
	"res://scripts/core/game_manager.gd",
	"res://scripts/core/audio_manager.gd",
	"res://scripts/core/ui_theme.gd",
	"res://scripts/data/data_loader.gd",
	"res://tests/smoke_test.gd",
]


func _init() -> void:
	var bad := 0
	for p in SCRIPTS:
		var s = load(p)
		if s == null or not s.can_instantiate():
			print("[CHECK] ✗ %s" % p)
			bad += 1
		else:
			print("[CHECK] ✓ %s" % p)
	print("[CHECK] 完成：失败 %d" % bad)
	quit(1 if bad > 0 else 0)
