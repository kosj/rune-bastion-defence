extends SceneTree
## 엔진과 엔진이 쓰는 외부 라이브러리의 라이선스 전문을 한 파일로 씁니다(MIT 등은 배포판에 고지가 필요).
## 사용: godot --headless --path . -s tools/dump_licenses.gd -- <출력 파일>

func _init() -> void:
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	out.store_line("Rune Bastion is made with Godot Engine (https://godotengine.org).\n")
	out.store_line("==== Godot Engine ====\n")
	out.store_line(Engine.get_license_text())
	out.store_line("\n==== Third-party components of Godot Engine ====\n")
	for c in Engine.get_copyright_info():
		out.store_line("* " + str(c["name"]))
		for part in c["parts"]:
			for who in part["copyright"]:
				out.store_line("    (c) " + str(who))
			out.store_line("    License: " + str(part["license"]))
		out.store_line("")
	out.store_line("\n==== License texts ====")
	var info := Engine.get_license_info()
	for k in info:
		out.store_line("\n---- %s ----\n\n%s" % [k, info[k]])
	out.close()
	quit()
