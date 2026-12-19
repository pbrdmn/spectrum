extends Control
## Phase 0 placeholder main scene.
## Confirms the project runs and surfaces the configured game version
## (application/config/version — see ADR-0012).

@onready var _version_label: Label = %VersionLabel

func _ready() -> void:
	var version: String = str(ProjectSettings.get_setting("application/config/version", "dev"))
	var godot_version: String = str(Engine.get_version_info().string)
	_version_label.text = "SPECTRUM  v%s\n\nPhase 0 scaffold — Godot %s\nMore fun than watching paint dry" % [version, godot_version]