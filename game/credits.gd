class_name Credits
extends Control
## Licence screen. Godot (MIT), its bundled libraries and the Japanese font (OFL) require their notices to ship.

signal closed

const FONT_LICENSE := "res://fonts/OFL-NotoSansJP.txt"


static func notice_text() -> String:
	var parts: Array[String] = []
	parts.append("このゲームは Godot Engine を使っています。\n\n" + Engine.get_license_text())
	parts.append("フォント: Noto Sans JP\n\n" + FileAccess.get_file_as_string(FONT_LICENSE))
	var lines: Array[String] = ["Godot Engine に含まれる部品"]
	for item in Engine.get_copyright_info():
		for part in item["parts"]:
			lines.append("%s: © %s (%s)" % [item["name"], ", ".join(part["copyright"]), part["license"]])
	parts.append("\n".join(lines))
	var licenses := Engine.get_license_info()
	for id in licenses:
		parts.append("%s\n\n%s" % [id, licenses[id]])
	return "\n\n----\n\n".join(parts)


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var back := ColorRect.new()
	back.color = Color(0.08, 0.09, 0.14)
	back.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(back)
	var text := RichTextLabel.new()  # scrolls by wheel or finger drag
	text.position = Vector2(60, 30)
	text.size = Vector2(1160, 580)
	text.add_theme_font_size_override("normal_font_size", 18)
	text.text = notice_text()
	add_child(text)
	var close := Button.new()
	close.text = "もどる"
	close.position = Vector2(440, 630)
	close.size = Vector2(400, 64)
	close.add_theme_font_size_override("font_size", 28)
	close.pressed.connect(func() -> void: closed.emit())
	add_child(close)
