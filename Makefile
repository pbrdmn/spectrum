# Spectrum build/test shortcuts.
# Override the Godot binary with: make build GODOT=/path/to/godot

GODOT ?= godot
TEST_TIMEOUT ?= 120

TEST_SCENES := \
	smoke_test \
	test_arena \
	test_player_model \
	test_customization \
	test_interpolation \
	test_third_person \
	test_hud_notifications \
	test_movement_feel \
	test_net \
	test_menu \
	test_settings \
	test_in_game_settings \
	test_mirror \
	test_props \
	test_splat_surfaces \
	test_floor_splats \
	test_match_flow \
	test_results_scroll \
	test_results_auto_ready \
	test_bot_smoke \
	test_bot_nav \
	test_bot_nav_maps \
	test_bot_smarts \
	test_powerup \
	test_vertical_powerups \
	test_lobby_lock \
	test_countdown_splat \
	test_lobby_auto_start \
	test_host_bot_start \
	test_host_lobby_return \
	test_lobby_vote \
	test_lobby_vote_ui \
	test_online \
	test_online_client \
	test_online_powerups \
	test_online_spire \
	test_explosion \
	test_scale \
	test_host_lan

.PHONY: all build export web linux windows server run run-server test test-rules test-scene clean-export help

all: build

build: export

# Build all export targets (web, Linux desktop, dedicated Linux server).
export:
	./tools/export.sh

web:
	$(GODOT) --headless --export-release "Web" export/web/index.html

linux:
	$(GODOT) --headless --export-release "Linux" export/linux/spectrum.x86_64

windows:
	@mkdir -p export/windows
	$(GODOT) --headless --export-release "Windows" export/windows/spectrum.exe

server:
	$(GODOT) --headless --export-release "LinuxServer" \
		export/linux-server/spectrum_server.x86_64

# Run from source.
run:
	$(GODOT) --path . res://scenes/bootstrap.tscn

run-server:
	$(GODOT) --headless --path . res://scenes/server.tscn

# Run the full headless test suite (rules script + every test scene).
test: test-rules
	@set -e; \
	for scene in $(TEST_SCENES); do \
		echo "=== $$scene"; \
		timeout $(TEST_TIMEOUT) $(GODOT) --headless --path . res://tests/$$scene.tscn; \
	done

test-rules:
	$(GODOT) --headless --path . --script res://tests/test_match_rules.gd

# Run one scene: make test-scene SCENE=test_arena
test-scene:
	$(GODOT) --headless --path . res://tests/$(SCENE).tscn

clean-export:
	rm -rf export/web/* export/linux/* export/linux-server/* export/windows/*

help:
	@echo "Targets:"
	@echo "  make build        Build all exports (web, linux, linux-server)"
	@echo "  make web|linux|windows|server   Build one export target"
	@echo "  make run          Run the game from source"
	@echo "  make run-server   Run the dedicated server from source"
	@echo "  make test         Run rules + all headless test scenes"
	@echo "  make test-rules   Run rules unit tests only"
	@echo "  make test-scene SCENE=test_arena   Run one test scene"
	@echo "  make clean-export Remove exported build outputs"
