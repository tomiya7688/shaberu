# First Playable Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development. Tasks run in parallel in separate git worktrees.

**Goal:** A stage you can play by voice or keyboard, plus one minigame, exported for Linux, Windows, Android.
**Architecture:** VoiceClassifier (pure DSP) -> VoiceInput (mic+keyboard, emits commands) -> Player. Scenes are built in code; each .tscn only attaches a script.
**Tech Stack:** Godot 4.7.2, typed GDScript.
**Spec:** docs/superpowers/specs/2026-12-24-voice-runner-design.md

## Global Constraints
- Godot 4.7.2, gl_compatibility renderer, 1280x720 viewport. `godot` is on PATH.
- No addons, no external assets, no network. Placeholder art via _draw().
- Commands are StringName: &"jump", &"turn", &"crouch".
- Tests: `godot --headless -s tests/run_tests.gd`. Files tests/test_*.gd extend RefCounted; each test_* method returns "" or a failure message.
- Run `godot --headless --import` once in a fresh worktree before testing.
- Touch only the files listed in your task.

## Review Focus
- Silence or room noise must produce no command.
- One sustained "a" must jump once, not repeatedly.
- "ya" must not also fire a jump.
- No microphone or permission denied: keyboard still works.
- Android: RECORD_AUDIO must be requested at runtime.

### Task 1: Voice recognition
**Files:** voice/voice_classifier.gd, voice/voice_input.gd, tests/test_voice.gd
**Produces:**
- `class_name VoiceClassifier extends RefCounted`; `func classify(samples: PackedFloat32Array, rate: float) -> StringName` for one frame of about 30 ms, returns &"a", &"u", &"i", &"" (silence/unknown). Formant-based (e.g. LPC); Japanese adult male and female vowels.
- `class_name VoiceInput extends Node`; `signal command(name: StringName, pressed: bool)`; `func push_frame(label: StringName) -> void` (state machine, testable without mic).
**Rules:** a voiced onset "a" -> jump once. "u" -> crouch pressed=true until it ends, then false. "ya" = "i" frames followed within 150 ms by "a" -> turn, and no jump. A label must persist 2 frames before acting. Keyboard: Space jump, Down crouch, Tab turn. Mic via AudioStreamMicrophone on a muted bus with AudioEffectCapture; on Android call OS.request_permission("RECORD_AUDIO").
**Tests:** synthesize vowels (impulse train through 2-3 formant resonators: a=800/1200, u=350/1300, i=300/2300 Hz) and assert classify labels; silence -> &""; push_frame sequences for the Rules and Review Focus lines 2 and 3.

### Task 2: Player
**Files:** game/player.gd, tests/test_player.gd
**Produces:** `class_name Player extends CharacterBody2D`; `var direction: int = 1`; `var crouching: bool`; `func jump() -> void`; `func turn() -> void`; `func set_crouch(on: bool) -> void`; `func handle_command(name: StringName, pressed: bool) -> void`; `func step_velocity(v: Vector2, on_floor: bool, delta: float) -> Vector2`. Constants SPEED=220, JUMP_VELOCITY=-520, GRAVITY=1400. Collision box 40x60, crouched 40x30 with feet fixed. _physics_process uses step_velocity and move_and_slide; draws a firefly with _draw().
**Tests:** auto-run velocity follows direction; turn flips it; jump applies only on floor and is not buffered in air; gravity; crouch changes box height and restores.

### Task 3: Stage and main scene
**Files:** game/main.gd, game/main.tscn, game/stage.gd, tests/test_stage.gd
**Consumes:** Player and VoiceInput signatures above (files arrive from other branches; load them with preload paths res://game/player.gd and res://voice/voice_input.gd only in main.gd).
**Produces:** `class_name Stage extends Node2D`; `signal cleared`; `signal fell`; `const SOLIDS: Array[Rect2]`; `const SPAWN: Vector2`; `const GOAL: Rect2`. One stage with: a pit (needs jump), a low ceiling (needs crouch), and a dead end reached only by turning back. main.gd wires VoiceInput.command to Player.handle_command, follows with Camera2D, respawns on fall, shows on-screen label of last command and controls (Japanese), and after clearing loads res://minigames/hold_voice.gd if it exists.
**Tests:** pit width < jump distance (SPEED*2*520/1400); low ceiling gap between 30 and 60 px; SPAWN is above a solid; does not reference other tasks' files.

### Task 4: Minigame
**Files:** minigames/hold_voice.gd, tests/test_minigame.gd
**Produces:** `extends Node2D`; `signal finished(success: bool)`; `func handle_command(name: StringName, pressed: bool) -> void`; `func advance(delta: float) -> void`. "真顔でうー": hold crouch ("う") and release as close as possible to 3.0 s; success if within 0.5 s; time out fail at 8 s. Japanese instructions and a silly face drawn with _draw().
**Tests:** release at 3.0 success; 1.0 fail; timeout fail; finished emitted once.
