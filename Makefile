build/web/index.html: objects/* scripts/* sprites/* sounds/* shaders/* menu/* objects/* project.godot
	mkdir -p build/web
	godot --headless --export-release "Web" build/web/index.html
