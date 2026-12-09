class_name ReplayExporter
extends Node

signal status_changed(text: String, progress: float, busy: bool)
signal export_finished(success: bool, message: String, saved_dir: String)

const GIF_FRAME_STEP: int = 4 # 60 Hz / 4 = 15 FPS
const GIF_MAX_WIDTH: int = 480
const GIF_MAX_HEIGHT: int = 270
const GIF_TRANSPARENT_INDEX: int = 255

const VIDEO_FRAME_STEP: int = 2 # 60 Hz / 2 = 30 FPS
const VIDEO_FPS: int = 30
const VIDEO_MAX_WIDTH: int = 960
const VIDEO_MAX_HEIGHT: int = 540

const LZW_HASH_SIZE: int = 8192
const LZW_HASH_MASK: int = 8191

var manager: Manager = null
var is_exporting: bool = false

var _cancel_requested: bool = false
var _worker_thread: Thread = null
var _thread_mutex: Mutex = Mutex.new()
var _thread_done: bool = false
var _thread_progress: float = 0.0
var _thread_status: String = ""
var _thread_result: Dictionary = {}

var _web_recording: bool = false
var _web_record_filename: String = ""
var _ffmpeg_checked: bool = false
var _ffmpeg_available: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	_cancel_requested = true
	if _web_recording and OS.has_feature("web"):
		JavaScriptBridge.eval("if (window.__hockeyReplayRec) { try { window.__hockeyReplayRec.cancel(); } catch(e) {} window.__hockeyReplayRec = null; }")
		_web_recording = false
	if _worker_thread != null and _worker_thread.is_started():
		_worker_thread.wait_to_finish()
		_worker_thread = null


func _process(_delta: float) -> void:
	if _worker_thread == null or not _worker_thread.is_started():
		return
	var done: bool = false
	var prog: float = 0.0
	var stat: String = ""
	var res: Dictionary = {}
	_thread_mutex.lock()
	done = _thread_done
	prog = _thread_progress
	stat = _thread_status
	if done:
		res = _thread_result
	_thread_mutex.unlock()

	if done:
		_worker_thread.wait_to_finish()
		_worker_thread = null
		is_exporting = false
		var ok: bool = bool(res.get("ok", false))
		var msg: String = str(res.get("message", ""))
		var saved_dir: String = str(res.get("dir", ""))
		status_changed.emit(msg, 1.0 if ok else 0.0, false)
		export_finished.emit(ok, msg, saved_dir)
	else:
		status_changed.emit(stat, prog, true)


func cancel_export() -> void:
	if not is_exporting:
		return
	_cancel_requested = true
	if _web_recording and OS.has_feature("web"):
		JavaScriptBridge.eval("if (window.__hockeyReplayRec) { try { window.__hockeyReplayRec.cancel(); } catch(e) {} window.__hockeyReplayRec = null; }")
		_web_recording = false
		if manager != null:
			manager.end_realtime_replay_record()
			manager.set_replay_export_ui_captured(false)
		is_exporting = false
		status_changed.emit("Export cancelled.", 0.0, false)
		export_finished.emit(false, "Export cancelled.", "")


func start_export(format: String) -> void:
	if is_exporting or manager == null or not manager.is_replay or manager.replay_count <= 0:
		return
	is_exporting = true
	_cancel_requested = false

	if format == "video" and OS.has_feature("web"):
		if _try_start_web_video_recording():
			return
		# Fallback to pure-GDScript AVI download if MediaRecorder is unavailable
		_run_video_export_async()
		return

	if format == "gif":
		_run_gif_export_async()
	else:
		_run_video_export_async()


func on_realtime_replay_pass_completed() -> void:
	if not _web_recording:
		return
	_web_recording = false
	if OS.has_feature("web"):
		JavaScriptBridge.eval("if (window.__hockeyReplayRec) { try { window.__hockeyReplayRec.stopAndDownload(); } catch(e) {} }")
	if manager != null:
		manager.end_realtime_replay_record()
		manager.set_replay_export_ui_captured(false)
	is_exporting = false
	var msg: String = "Downloaded %s" % _web_record_filename
	status_changed.emit(msg, 1.0, false)
	export_finished.emit(true, msg, "")


func _make_timestamp_name(prefix: String, ext: String) -> String:
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	return "%s_%04d%02d%02d_%02d%02d%02d.%s" % [
		prefix,
		int(dt.get("year", 2026)),
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
		int(dt.get("second", 0)),
		ext,
	]


func _ensure_replays_dir() -> String:
	var abs_dir: String = ProjectSettings.globalize_path("user://replays")
	DirAccess.make_dir_recursive_absolute(abs_dir)
	return abs_dir


func _compute_target_size(src_w: int, src_h: int, max_w: int, max_h: int, even_only: bool) -> Vector2i:
	if src_w <= 0 or src_h <= 0:
		return Vector2i(max_w, max_h)
	var scale: float = minf(1.0, minf(float(max_w) / float(src_w), float(max_h) / float(src_h)))
	var w: int = maxi(2, int(round(float(src_w) * scale)))
	var h: int = maxi(2, int(round(float(src_h) * scale)))
	if even_only:
		w = maxi(2, w & ~1)
		h = maxi(2, h & ~1)
	return Vector2i(w, h)


func _try_start_web_video_recording() -> bool:
	var base_name: String = _make_timestamp_name("hockey_replay", "")
	base_name = base_name.trim_suffix(".")
	var js_check := """
(function() {
	var canvas = document.querySelector('canvas');
	if (!canvas || typeof canvas.captureStream !== 'function' || typeof MediaRecorder === 'undefined') {
		return '';
	}
	var candidates = [
		{ mime: 'video/webm;codecs=vp9', ext: 'webm' },
		{ mime: 'video/webm;codecs=vp8', ext: 'webm' },
		{ mime: 'video/webm', ext: 'webm' },
		{ mime: 'video/mp4', ext: 'mp4' }
	];
	for (var i = 0; i < candidates.length; i++) {
		if (MediaRecorder.isTypeSupported(candidates[i].mime)) {
			return candidates[i].mime + '|' + candidates[i].ext;
		}
	}
	return '';
})();
"""
	var supported: String = str(JavaScriptBridge.eval(js_check))
	if supported == "" or not supported.contains("|"):
		return false

	var parts: PackedStringArray = supported.split("|")
	var mime_type: String = parts[0]
	var ext: String = parts[1]
	_web_record_filename = "%s.%s" % [base_name, ext]

	manager.set_replay_export_ui_captured(true)
	manager.begin_realtime_replay_record()
	_web_recording = true
	status_changed.emit("Recording video...", 0.0, true)

	var js_start := """
(function() {
	var canvas = document.querySelector('canvas');
	var stream = canvas.captureStream(30);
	var chunks = [];
	var cancelled = false;
	var recorder = new MediaRecorder(stream, { mimeType: '%s', videoBitsPerSecond: 4000000 });
	recorder.ondataavailable = function(e) {
		if (e.data && e.data.size > 0) chunks.push(e.data);
	};
	recorder.onstop = function() {
		try { stream.getTracks().forEach(function(t) { t.stop(); }); } catch(e) {}
		if (cancelled || chunks.length === 0) return;
		var blob = new Blob(chunks, { type: '%s' });
		var url = URL.createObjectURL(blob);
		var a = document.createElement('a');
		a.href = url;
		a.download = '%s';
		document.body.appendChild(a);
		a.click();
		document.body.removeChild(a);
		setTimeout(function() { URL.revokeObjectURL(url); }, 10000);
	};
	window.__hockeyReplayRec = {
		stopAndDownload: function() {
			if (recorder.state !== 'inactive') recorder.stop();
		},
		cancel: function() {
			cancelled = true;
			if (recorder.state !== 'inactive') recorder.stop();
		}
	};
	recorder.start(100);
})();
""" % [mime_type, mime_type, _web_record_filename]
	JavaScriptBridge.eval(js_start)
	return true


func _run_gif_export_async() -> void:
	var total_frames: int = manager.replay_count
	if total_frames <= 0:
		is_exporting = false
		export_finished.emit(false, "No replay frames available.", "")
		return

	var offsets: Array[int] = []
	var off: int = 0
	while off < total_frames:
		offsets.append(off)
		off += GIF_FRAME_STEP
	if offsets.is_empty():
		offsets.append(0)

	var delays: PackedInt32Array = PackedInt32Array()
	delays.resize(offsets.size())
	for i in range(offsets.size()):
		# 7, 7, 6 cs pattern = 20 cs per 3 frames = exact 15.0 FPS
		delays[i] = 6 if (i % 3 == 2) else 7

	status_changed.emit("Capturing replay frames...", 0.0, true)
	manager.set_replay_export_ui_captured(true)
	manager.begin_capture_control()

	var viewport: Viewport = get_viewport()
	var raw_frames: Array[PackedByteArray] = []
	var target_w: int = 0
	var target_h: int = 0
	var prev_offset: int = -1

	for i in range(offsets.size()):
		while get_tree().paused and not _cancel_requested and manager != null and manager.is_replay:
			await get_tree().process_frame
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		var cur_offset: int = offsets[i]
		manager.set_replay_capture_frame(prev_offset, cur_offset)
		prev_offset = cur_offset

		await get_tree().process_frame
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		await RenderingServer.frame_post_draw
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		if get_tree().paused:
			continue

		var tex: ViewportTexture = viewport.get_texture()
		if tex == null:
			continue
		var img: Image = tex.get_image()
		if img == null or img.is_empty():
			continue
		if target_w == 0:
			var sz: Vector2i = _compute_target_size(img.get_width(), img.get_height(), GIF_MAX_WIDTH, GIF_MAX_HEIGHT, false)
			target_w = sz.x
			target_h = sz.y
		if img.get_width() != target_w or img.get_height() != target_h:
			img.resize(target_w, target_h, Image.INTERPOLATE_BILINEAR)
		if img.get_format() != Image.FORMAT_RGB8:
			img.convert(Image.FORMAT_RGB8)
		raw_frames.append(img.get_data())

	if manager != null:
		manager.end_capture_control()
		manager.set_replay_export_ui_captured(false)

	if _cancel_requested or manager == null or not manager.is_replay or raw_frames.is_empty():
		is_exporting = false
		var cancel_msg: String = "Export cancelled." if _cancel_requested else "Failed to capture frames."
		status_changed.emit(cancel_msg, 0.0, false)
		export_finished.emit(false, cancel_msg, "")
		return

	if raw_frames.size() < delays.size():
		delays.resize(raw_frames.size())

	var filename: String = _make_timestamp_name("hockey_replay", "gif")

	if OS.has_feature("web"):
		status_changed.emit("Encoding GIF...", 0.05, true)
		var gif_bytes: PackedByteArray = await _encode_gif_chunked(raw_frames, target_w, target_h, delays)
		if _cancel_requested or gif_bytes.is_empty():
			is_exporting = false
			status_changed.emit("Export cancelled.", 0.0, false)
			export_finished.emit(false, "Export cancelled.", "")
			return
		JavaScriptBridge.download_buffer(gif_bytes, filename, "image/gif")
		is_exporting = false
		var msg: String = "Downloaded %s" % filename
		status_changed.emit(msg, 1.0, false)
		export_finished.emit(true, msg, "")
	else:
		var abs_dir: String = _ensure_replays_dir()
		var full_path: String = abs_dir.path_join(filename)
		_start_thread_job(
			_encode_gif_thread.bind(raw_frames, target_w, target_h, delays, full_path, abs_dir, filename),
			"Encoding GIF..."
		)


func _run_video_export_async() -> void:
	var total_frames: int = manager.replay_count
	if total_frames <= 0:
		is_exporting = false
		export_finished.emit(false, "No replay frames available.", "")
		return

	var offsets: Array[int] = []
	var off: int = 0
	while off < total_frames:
		offsets.append(off)
		off += VIDEO_FRAME_STEP
	if offsets.is_empty():
		offsets.append(0)

	status_changed.emit("Capturing video frames...", 0.0, true)
	manager.set_replay_export_ui_captured(true)
	manager.begin_capture_control()

	var viewport: Viewport = get_viewport()
	var jpeg_frames: Array[PackedByteArray] = []
	var target_w: int = 0
	var target_h: int = 0
	var prev_offset: int = -1

	for i in range(offsets.size()):
		while get_tree().paused and not _cancel_requested and manager != null and manager.is_replay:
			await get_tree().process_frame
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		var cur_offset: int = offsets[i]
		manager.set_replay_capture_frame(prev_offset, cur_offset)
		prev_offset = cur_offset

		await get_tree().process_frame
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		await RenderingServer.frame_post_draw
		if _cancel_requested or manager == null or not manager.is_replay:
			break
		if get_tree().paused:
			continue

		var tex: ViewportTexture = viewport.get_texture()
		if tex == null:
			continue
		var img: Image = tex.get_image()
		if img == null or img.is_empty():
			continue
		if target_w == 0:
			var sz: Vector2i = _compute_target_size(img.get_width(), img.get_height(), VIDEO_MAX_WIDTH, VIDEO_MAX_HEIGHT, true)
			target_w = sz.x
			target_h = sz.y
		if img.get_width() != target_w or img.get_height() != target_h:
			img.resize(target_w, target_h, Image.INTERPOLATE_BILINEAR)
		if img.get_format() != Image.FORMAT_RGB8:
			img.convert(Image.FORMAT_RGB8)
		jpeg_frames.append(img.save_jpg_to_buffer(0.90))

	if manager != null:
		manager.end_capture_control()
		manager.set_replay_export_ui_captured(false)

	if _cancel_requested or manager == null or not manager.is_replay or jpeg_frames.is_empty():
		is_exporting = false
		var cancel_msg: String = "Export cancelled." if _cancel_requested else "Failed to capture video frames."
		status_changed.emit(cancel_msg, 0.0, false)
		export_finished.emit(false, cancel_msg, "")
		return

	if OS.has_feature("web"):
		status_changed.emit("Packing AVI video...", 0.7, true)
		await get_tree().process_frame
		var avi_bytes: PackedByteArray = build_mjpeg_avi(jpeg_frames, target_w, target_h, VIDEO_FPS)
		var filename: String = _make_timestamp_name("hockey_replay", "avi")
		JavaScriptBridge.download_buffer(avi_bytes, filename, "video/x-msvideo")
		is_exporting = false
		var msg: String = "Downloaded %s" % filename
		status_changed.emit(msg, 1.0, false)
		export_finished.emit(true, msg, "")
	else:
		var abs_dir: String = _ensure_replays_dir()
		var base_name: String = _make_timestamp_name("hockey_replay", "").trim_suffix(".")
		_start_thread_job(
			_encode_video_thread.bind(jpeg_frames, target_w, target_h, VIDEO_FPS, abs_dir, base_name),
			"Encoding video..."
		)


func _start_thread_job(callable: Callable, initial_status: String) -> void:
	_thread_mutex.lock()
	_thread_done = false
	_thread_progress = 0.02
	_thread_status = initial_status
	_thread_result = {}
	_thread_mutex.unlock()
	status_changed.emit(initial_status, 0.02, true)
	_worker_thread = Thread.new()
	_worker_thread.start(callable)


func _set_thread_progress(status_text: String, progress: float) -> void:
	_thread_mutex.lock()
	_thread_status = status_text
	_thread_progress = clampf(progress, 0.0, 1.0)
	_thread_mutex.unlock()


func _finish_thread_job(ok: bool, message: String, dir_path: String) -> void:
	_thread_mutex.lock()
	_thread_result = {"ok": ok, "message": message, "dir": dir_path}
	_thread_done = true
	_thread_mutex.unlock()


# ---------------------------------------------------------------------------
# Background Thread Workers (Desktop)
# ---------------------------------------------------------------------------

func _encode_gif_thread(
	raw_frames: Array[PackedByteArray],
	width: int,
	height: int,
	delays: PackedInt32Array,
	full_path: String,
	abs_dir: String,
	filename: String
) -> void:
	_set_thread_progress("Building palette...", 0.05)
	var palette: PackedByteArray = _build_adaptive_palette(raw_frames, width, height)
	var lut: PackedInt32Array = PackedInt32Array()
	lut.resize(32768)
	lut.fill(-1)

	var spb := StreamPeerBuffer.new()
	_write_gif_header(spb, width, height, palette)

	var prev_indices: PackedByteArray = PackedByteArray()
	var frame_count: int = raw_frames.size()

	for i in range(frame_count):
		if _cancel_requested:
			_finish_thread_job(false, "Export cancelled.", "")
			return
		var pct: float = 0.1 + 0.85 * (float(i) / float(maxi(1, frame_count)))
		_set_thread_progress("Encoding GIF (%d/%d)..." % [i + 1, frame_count], pct)
		var cur_indices: PackedByteArray = _quantize_frame(raw_frames[i], width * height, palette, lut)
		_write_gif_frame(spb, cur_indices, prev_indices, width, height, delays[i], i == 0)
		prev_indices = cur_indices

	spb.put_u8(0x3B) # GIF Trailer
	_set_thread_progress("Writing file...", 0.97)

	var file := FileAccess.open(full_path, FileAccess.WRITE)
	if file == null:
		_finish_thread_job(false, "Failed to save %s" % filename, abs_dir)
		return
	file.store_buffer(spb.data_array)
	file.close()
	_finish_thread_job(true, "Saved %s" % filename, abs_dir)


func _encode_video_thread(
	jpeg_frames: Array[PackedByteArray],
	width: int,
	height: int,
	fps: int,
	abs_dir: String,
	base_name: String
) -> void:
	if _cancel_requested:
		_finish_thread_job(false, "Export cancelled.", "")
		return

	if _is_ffmpeg_available():
		_set_thread_progress("Encoding MP4 with ffmpeg...", 0.2)
		var tmp_dir: String = abs_dir.path_join(".tmp_%s" % base_name)
		DirAccess.make_dir_recursive_absolute(tmp_dir)
		var frame_count: int = jpeg_frames.size()
		var write_ok: bool = true
		for i in range(frame_count):
			if _cancel_requested:
				_remove_dir_recursive(tmp_dir)
				_finish_thread_job(false, "Export cancelled.", "")
				return
			var fpath: String = tmp_dir.path_join("frame_%04d.jpg" % i)
			var f := FileAccess.open(fpath, FileAccess.WRITE)
			if f == null:
				write_ok = false
				break
			f.store_buffer(jpeg_frames[i])
			f.close()
			if i % 15 == 0:
				_set_thread_progress("Preparing video frames...", 0.2 + 0.35 * (float(i) / float(maxi(1, frame_count))))

		if write_ok:
			_set_thread_progress("Encoding MP4...", 0.65)
			var mp4_name: String = "%s.mp4" % base_name
			var mp4_path: String = abs_dir.path_join(mp4_name)
			var input_pattern: String = tmp_dir.path_join("frame_%04d.jpg")
			var output: Array = []
			var args: PackedStringArray = PackedStringArray([
				"-y",
				"-framerate", str(fps),
				"-i", input_pattern,
				"-c:v", "libx264",
				"-pix_fmt", "yuv420p",
				"-movflags", "+faststart",
				"-crf", "20",
				mp4_path,
			])
			var exit_code: int = OS.execute("ffmpeg", args, output, true)
			_remove_dir_recursive(tmp_dir)
			if exit_code == 0 and FileAccess.file_exists(mp4_path):
				_finish_thread_job(true, "Saved %s" % mp4_name, abs_dir)
				return
		else:
			_remove_dir_recursive(tmp_dir)

	# Zero-dependency fallback: Pure-GDScript MJPEG AVI
	_set_thread_progress("Packing AVI video...", 0.75)
	var avi_bytes: PackedByteArray = build_mjpeg_avi(jpeg_frames, width, height, fps)
	var avi_name: String = "%s.avi" % base_name
	var avi_path: String = abs_dir.path_join(avi_name)
	var out_file := FileAccess.open(avi_path, FileAccess.WRITE)
	if out_file == null:
		_finish_thread_job(false, "Failed to save %s" % avi_name, abs_dir)
		return
	out_file.store_buffer(avi_bytes)
	out_file.close()
	_finish_thread_job(true, "Saved %s" % avi_name, abs_dir)


func _is_ffmpeg_available() -> bool:
	if _ffmpeg_checked:
		return _ffmpeg_available
	_ffmpeg_checked = true
	if OS.has_feature("web"):
		_ffmpeg_available = false
		return false
	var output: Array = []
	var code: int = OS.execute("ffmpeg", PackedStringArray(["-version"]), output, true)
	_ffmpeg_available = (code == 0)
	return _ffmpeg_available


func _remove_dir_recursive(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fname: String = da.get_next()
	while fname != "":
		if fname != "." and fname != "..":
			da.remove(fname)
		fname = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(dir_path)


# ---------------------------------------------------------------------------
# Web Async Chunked GIF Encoder (keeps browser responsive without Threads)
# ---------------------------------------------------------------------------

func _encode_gif_chunked(
	raw_frames: Array[PackedByteArray],
	width: int,
	height: int,
	delays: PackedInt32Array
) -> PackedByteArray:
	status_changed.emit("Building palette...", 0.05, true)
	await get_tree().process_frame
	if _cancel_requested:
		return PackedByteArray()

	var palette: PackedByteArray = _build_adaptive_palette(raw_frames, width, height)
	var lut: PackedInt32Array = PackedInt32Array()
	lut.resize(32768)
	lut.fill(-1)

	var spb := StreamPeerBuffer.new()
	_write_gif_header(spb, width, height, palette)

	var prev_indices: PackedByteArray = PackedByteArray()
	var frame_count: int = raw_frames.size()

	for i in range(frame_count):
		if _cancel_requested:
			return PackedByteArray()
		var pct: float = 0.1 + 0.88 * (float(i) / float(maxi(1, frame_count)))
		status_changed.emit("Encoding GIF (%d/%d)..." % [i + 1, frame_count], pct, true)
		var cur_indices: PackedByteArray = _quantize_frame(raw_frames[i], width * height, palette, lut)
		_write_gif_frame(spb, cur_indices, prev_indices, width, height, delays[i], i == 0)
		prev_indices = cur_indices
		await get_tree().process_frame

	spb.put_u8(0x3B)
	return spb.data_array


# ---------------------------------------------------------------------------
# Pure-GDScript GIF89a Encoder (Median-Cut Palette + Delta Transparency + LZW)
# ---------------------------------------------------------------------------

static func _build_adaptive_palette(raw_frames: Array[PackedByteArray], width: int, height: int) -> PackedByteArray:
	# Sample up to ~8192 pixels across all frames and deduplicate in 5-bit RGB buckets
	var pixel_count: int = width * height
	var frame_count: int = raw_frames.size()
	var sample_stride_frames: int = maxi(1, int(ceil(float(frame_count) / 16.0)))
	var samples_per_frame: int = 512
	var pixel_stride: int = maxi(1, int(floor(float(pixel_count) / float(samples_per_frame))))

	var bucket_r: Dictionary = {}
	var bucket_g: Dictionary = {}
	var bucket_b: Dictionary = {}
	var bucket_w: Dictionary = {}

	var f_idx: int = 0
	while f_idx < frame_count:
		var data: PackedByteArray = raw_frames[f_idx]
		var p: int = 0
		while p < pixel_count:
			var o: int = p * 3
			var r: int = data[o]
			var g: int = data[o + 1]
			var b: int = data[o + 2]
			var key: int = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
			if bucket_w.has(key):
				bucket_r[key] = int(bucket_r[key]) + r
				bucket_g[key] = int(bucket_g[key]) + g
				bucket_b[key] = int(bucket_b[key]) + b
				bucket_w[key] = int(bucket_w[key]) + 1
			else:
				bucket_r[key] = r
				bucket_g[key] = g
				bucket_b[key] = b
				bucket_w[key] = 1
			p += pixel_stride
		f_idx += sample_stride_frames

	# Build unique color entries: [r, g, b, weight]
	var colors: Array = []
	for key in bucket_w:
		var w: int = int(bucket_w[key])
		var wf: float = float(w)
		colors.append([
			int(round(float(bucket_r[key]) / wf)),
			int(round(float(bucket_g[key]) / wf)),
			int(round(float(bucket_b[key]) / wf)),
			w,
		])

	if colors.is_empty():
		colors.append([0, 0, 0, 1])

	# Median-cut into up to 255 buckets (index 255 reserved for transparency)
	var boxes: Array = [colors]
	var max_colors: int = 255

	while boxes.size() < max_colors:
		var best_idx: int = -1
		var best_score: float = -1.0
		var best_channel: int = 0

		for bi in range(boxes.size()):
			var box: Array = boxes[bi]
			if box.size() < 2:
				continue
			var min_r: int = 255
			var max_r: int = 0
			var min_g: int = 255
			var max_g: int = 0
			var min_b: int = 255
			var max_b: int = 0
			var total_w: int = 0
			for c in box:
				var cr: int = c[0]
				var cg: int = c[1]
				var cb: int = c[2]
				if cr < min_r: min_r = cr
				if cr > max_r: max_r = cr
				if cg < min_g: min_g = cg
				if cg > max_g: max_g = cg
				if cb < min_b: min_b = cb
				if cb > max_b: max_b = cb
				total_w += int(c[3])
			var rr: int = max_r - min_r
			var gr: int = max_g - min_g
			var br: int = max_b - min_b
			var ch: int = 0
			var span: int = rr
			if gr >= rr and gr >= br:
				ch = 1
				span = gr
			elif br >= rr and br >= gr:
				ch = 2
				span = br
			if span <= 0:
				continue
			var score: float = float(span) * sqrt(float(total_w))
			if score > best_score:
				best_score = score
				best_idx = bi
				best_channel = ch

		if best_idx < 0:
			break

		var split_box: Array = boxes[best_idx]
		if best_channel == 0:
			split_box.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		elif best_channel == 1:
			split_box.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
		else:
			split_box.sort_custom(func(a: Array, b: Array) -> bool: return a[2] < b[2])

		var half_idx: int = split_box.size() >> 1
		var left_box: Array = split_box.slice(0, half_idx)
		var right_box: Array = split_box.slice(half_idx)
		boxes[best_idx] = left_box
		boxes.append(right_box)

	var palette: PackedByteArray = PackedByteArray()
	palette.resize(256 * 3)
	palette.fill(0)

	for i in range(mini(boxes.size(), max_colors)):
		var box: Array = boxes[i]
		var sum_r: int = 0
		var sum_g: int = 0
		var sum_b: int = 0
		var sum_w: int = 0
		for c in box:
			var w: int = int(c[3])
			sum_r += int(c[0]) * w
			sum_g += int(c[1]) * w
			sum_b += int(c[2]) * w
			sum_w += w
		if sum_w > 0:
			palette[i * 3] = clampi(int(round(float(sum_r) / float(sum_w))), 0, 255)
			palette[i * 3 + 1] = clampi(int(round(float(sum_g) / float(sum_w))), 0, 255)
			palette[i * 3 + 2] = clampi(int(round(float(sum_b) / float(sum_w))), 0, 255)

	return palette


static func _find_nearest_palette_color(palette: PackedByteArray, r: int, g: int, b: int) -> int:
	var best_idx: int = 0
	var best_dist: int = 2147483647
	for i in range(255):
		var o: int = i * 3
		var dr: int = r - palette[o]
		var dg: int = g - palette[o + 1]
		var db: int = b - palette[o + 2]
		var d: int = dr * dr * 2 + dg * dg * 4 + db * db
		if d < best_dist:
			best_dist = d
			best_idx = i
			if d == 0:
				return i
	return best_idx


static func _quantize_frame(rgb: PackedByteArray, pixel_count: int, palette: PackedByteArray, lut: PackedInt32Array) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(pixel_count)
	var o: int = 0
	for p in range(pixel_count):
		var r: int = rgb[o]
		var g: int = rgb[o + 1]
		var b: int = rgb[o + 2]
		o += 3
		var key: int = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
		var idx: int = lut[key]
		if idx < 0:
			idx = _find_nearest_palette_color(palette, r, g, b)
			lut[key] = idx
		out[p] = idx
	return out


static func _write_gif_header(spb: StreamPeerBuffer, width: int, height: int, palette: PackedByteArray) -> void:
	# Header: GIF89a
	spb.put_data("GIF89a".to_ascii_buffer())
	# Logical Screen Descriptor
	spb.put_u16(width)
	spb.put_u16(height)
	spb.put_u8(0xF7) # Global Color Table Flag=1, ColorRes=7, Sort=0, Size=7 (256 colors)
	spb.put_u8(0)    # Background Color Index
	spb.put_u8(0)    # Pixel Aspect Ratio
	# Global Color Table (768 bytes)
	spb.put_data(palette)
	# NETSCAPE2.0 Infinite Loop Application Extension
	spb.put_u8(0x21)
	spb.put_u8(0xFF)
	spb.put_u8(0x0B)
	spb.put_data("NETSCAPE2.0".to_ascii_buffer())
	spb.put_u8(0x03)
	spb.put_u8(0x01)
	spb.put_u16(0) # Loop forever
	spb.put_u8(0x00)


static func _write_gif_frame(
	spb: StreamPeerBuffer,
	cur_indices: PackedByteArray,
	prev_indices: PackedByteArray,
	width: int,
	height: int,
	delay_cs: int,
	is_first: bool
) -> void:
	var left: int = 0
	var top: int = 0
	var sub_w: int = width
	var sub_h: int = height
	var sub_pixels: PackedByteArray
	var use_transparency: bool = false

	if is_first or prev_indices.size() != cur_indices.size():
		sub_pixels = cur_indices
	else:
		use_transparency = true
		var min_x: int = width
		var min_y: int = height
		var max_x: int = -1
		var max_y: int = -1
		var idx: int = 0
		for y in range(height):
			for x in range(width):
				if cur_indices[idx] != prev_indices[idx]:
					if x < min_x: min_x = x
					if x > max_x: max_x = x
					if y < min_y: min_y = y
					if y > max_y: max_y = y
				idx += 1

		if max_x < min_x:
			# Identical frame: emit a 1x1 transparent patch
			left = 0
			top = 0
			sub_w = 1
			sub_h = 1
			sub_pixels = PackedByteArray([GIF_TRANSPARENT_INDEX])
		else:
			left = min_x
			top = min_y
			sub_w = max_x - min_x + 1
			sub_h = max_y - min_y + 1
			sub_pixels = PackedByteArray()
			sub_pixels.resize(sub_w * sub_h)
			var dst: int = 0
			for y in range(min_y, max_y + 1):
				var row_off: int = y * width + min_x
				for x in range(sub_w):
					var p_idx: int = row_off + x
					var c_val: int = cur_indices[p_idx]
					sub_pixels[dst] = GIF_TRANSPARENT_INDEX if (c_val == prev_indices[p_idx]) else c_val
					dst += 1

	# Graphic Control Extension
	spb.put_u8(0x21)
	spb.put_u8(0xF9)
	spb.put_u8(0x04)
	# Disposal = 1 (Do Not Dispose: 0x04), Transparent Color Flag = bit 0
	spb.put_u8(0x05 if use_transparency else 0x04)
	spb.put_u16(delay_cs)
	spb.put_u8(GIF_TRANSPARENT_INDEX if use_transparency else 0)
	spb.put_u8(0x00)

	# Image Descriptor
	spb.put_u8(0x2C)
	spb.put_u16(left)
	spb.put_u16(top)
	spb.put_u16(sub_w)
	spb.put_u16(sub_h)
	spb.put_u8(0x00)

	# LZW Compressed Image Data (min_code_size = 8)
	_write_lzw_data(spb, sub_pixels)


static func _write_lzw_data(spb: StreamPeerBuffer, pixels: PackedByteArray) -> void:
	const MIN_CODE_SIZE: int = 8
	const CLEAR_CODE: int = 256
	const EOI_CODE: int = 257

	spb.put_u8(MIN_CODE_SIZE)

	var ht_keys := PackedInt32Array()
	ht_keys.resize(LZW_HASH_SIZE)
	ht_keys.fill(-1)
	var ht_vals := PackedInt32Array()
	ht_vals.resize(LZW_HASH_SIZE)

	var sub_block := PackedByteArray()
	sub_block.resize(255)
	var sub_len: int = 0

	var code_size: int = MIN_CODE_SIZE + 1 # 9
	var next_code: int = EOI_CODE + 1      # 258
	var max_code_for_size: int = 1 << code_size # 512

	var bit_buf: int = 0
	var bit_count: int = 0

	# Emit initial CLEAR_CODE
	bit_buf |= (CLEAR_CODE << bit_count)
	bit_count += code_size
	while bit_count >= 8:
		sub_block[sub_len] = bit_buf & 0xFF
		sub_len += 1
		bit_buf >>= 8
		bit_count -= 8
		if sub_len == 255:
			spb.put_u8(255)
			spb.put_data(sub_block)
			sub_len = 0

	var n: int = pixels.size()
	if n > 0:
		var prefix: int = pixels[0]
		for i in range(1, n):
			var k: int = pixels[i]
			var key: int = (prefix << 8) | k
			var slot: int = ((key * 40503) ^ (key >> 6)) & LZW_HASH_MASK
			var found: bool = false
			while true:
				var hk: int = ht_keys[slot]
				if hk == -1:
					break
				if hk == key:
					prefix = ht_vals[slot]
					found = true
					break
				slot = (slot + 1) & LZW_HASH_MASK

			if found:
				continue

			# Emit prefix
			bit_buf |= (prefix << bit_count)
			bit_count += code_size
			while bit_count >= 8:
				sub_block[sub_len] = bit_buf & 0xFF
				sub_len += 1
				bit_buf >>= 8
				bit_count -= 8
				if sub_len == 255:
					spb.put_u8(255)
					spb.put_data(sub_block)
					sub_len = 0

			if next_code < 4096:
				ht_keys[slot] = key
				ht_vals[slot] = next_code
				if next_code == max_code_for_size and code_size < 12:
					code_size += 1
					max_code_for_size = 1 << code_size
				next_code += 1
			else:
				# Dictionary full: emit CLEAR_CODE and reset
				bit_buf |= (CLEAR_CODE << bit_count)
				bit_count += code_size
				while bit_count >= 8:
					sub_block[sub_len] = bit_buf & 0xFF
					sub_len += 1
					bit_buf >>= 8
					bit_count -= 8
					if sub_len == 255:
						spb.put_u8(255)
						spb.put_data(sub_block)
						sub_len = 0
				ht_keys.fill(-1)
				code_size = MIN_CODE_SIZE + 1
				next_code = EOI_CODE + 1
				max_code_for_size = 1 << code_size

			prefix = k

		# Emit final prefix
		bit_buf |= (prefix << bit_count)
		bit_count += code_size
		while bit_count >= 8:
			sub_block[sub_len] = bit_buf & 0xFF
			sub_len += 1
			bit_buf >>= 8
			bit_count -= 8
			if sub_len == 255:
				spb.put_u8(255)
				spb.put_data(sub_block)
				sub_len = 0

		# Decoder adds one entry after reading final prefix; match bit-width bump before EOI
		if next_code == max_code_for_size and code_size < 12:
			code_size += 1

	# Emit EOI_CODE
	bit_buf |= (EOI_CODE << bit_count)
	bit_count += code_size
	while bit_count >= 8:
		sub_block[sub_len] = bit_buf & 0xFF
		sub_len += 1
		bit_buf >>= 8
		bit_count -= 8
		if sub_len == 255:
			spb.put_u8(255)
			spb.put_data(sub_block)
			sub_len = 0

	# Flush remaining partial byte
	if bit_count > 0:
		sub_block[sub_len] = bit_buf & 0xFF
		sub_len += 1
		if sub_len == 255:
			spb.put_u8(255)
			spb.put_data(sub_block)
			sub_len = 0

	# Flush remaining sub-block
	if sub_len > 0:
		spb.put_u8(sub_len)
		spb.put_data(sub_block.slice(0, sub_len))

	# Block terminator
	spb.put_u8(0x00)


# ---------------------------------------------------------------------------
# Pure-GDScript MJPEG AVI Container Builder (Zero External Dependencies)
# ---------------------------------------------------------------------------

static func build_mjpeg_avi(jpeg_frames: Array[PackedByteArray], width: int, height: int, fps: int) -> PackedByteArray:
	var frame_count: int = jpeg_frames.size()
	var max_frame_size: int = 0
	var movi_payload_size: int = 4 # "movi"
	for jf in jpeg_frames:
		var sz: int = jf.size()
		if sz > max_frame_size:
			max_frame_size = sz
		var padded: int = sz + (sz & 1)
		movi_payload_size += 8 + padded

	# Sizes of header sub-chunks:
	# strh chunk = 8 + 56 = 64
	# strf chunk = 8 + 40 = 48
	# LIST strl = 12 + 64 + 48 = 124 (payload = 4 + 64 + 48 = 116)
	# avih chunk = 8 + 56 = 64
	# LIST hdrl = 12 + 64 + 124 = 200 (payload = 4 + 64 + 124 = 192)
	var strl_payload_size: int = 4 + 64 + 48
	var hdrl_payload_size: int = 4 + 64 + (8 + strl_payload_size)
	var idx1_payload_size: int = frame_count * 16
	var riff_payload_size: int = 4 + (8 + hdrl_payload_size) + (8 + movi_payload_size) + (8 + idx1_payload_size)

	var spb := StreamPeerBuffer.new()
	var usec_per_frame: int = int(round(1000000.0 / float(maxi(1, fps))))

	# RIFF AVI header
	spb.put_data("RIFF".to_ascii_buffer())
	spb.put_u32(riff_payload_size)
	spb.put_data("AVI ".to_ascii_buffer())

	# LIST hdrl
	spb.put_data("LIST".to_ascii_buffer())
	spb.put_u32(hdrl_payload_size)
	spb.put_data("hdrl".to_ascii_buffer())

	# avih (56 bytes)
	spb.put_data("avih".to_ascii_buffer())
	spb.put_u32(56)
	spb.put_u32(usec_per_frame)               # dwMicroSecPerFrame
	spb.put_u32(max_frame_size * fps)         # dwMaxBytesPerSec
	spb.put_u32(0)                            # dwPaddingGranularity
	spb.put_u32(0x10)                         # dwFlags = AVIF_HASINDEX
	spb.put_u32(frame_count)                  # dwTotalFrames
	spb.put_u32(0)                            # dwInitialFrames
	spb.put_u32(1)                            # dwStreams
	spb.put_u32(max_frame_size)               # dwSuggestedBufferSize
	spb.put_u32(width)                        # dwWidth
	spb.put_u32(height)                       # dwHeight
	spb.put_u32(0)                            # dwReserved[0]
	spb.put_u32(0)                            # dwReserved[1]
	spb.put_u32(0)                            # dwReserved[2]
	spb.put_u32(0)                            # dwReserved[3]

	# LIST strl
	spb.put_data("LIST".to_ascii_buffer())
	spb.put_u32(strl_payload_size)
	spb.put_data("strl".to_ascii_buffer())

	# strh (56 bytes)
	spb.put_data("strh".to_ascii_buffer())
	spb.put_u32(56)
	spb.put_data("vids".to_ascii_buffer())    # fccType
	spb.put_data("MJPG".to_ascii_buffer())    # fccHandler
	spb.put_u32(0)                            # dwFlags
	spb.put_u16(0)                            # wPriority
	spb.put_u16(0)                            # wLanguage
	spb.put_u32(0)                            # dwInitialFrames
	spb.put_u32(1)                            # dwScale
	spb.put_u32(fps)                          # dwRate
	spb.put_u32(0)                            # dwStart
	spb.put_u32(frame_count)                  # dwLength
	spb.put_u32(max_frame_size)               # dwSuggestedBufferSize
	spb.put_u32(0xFFFFFFFF)                   # dwQuality (default)
	spb.put_u32(0)                            # dwSampleSize
	spb.put_u16(0)                            # rcFrame.left
	spb.put_u16(0)                            # rcFrame.top
	spb.put_u16(width)                        # rcFrame.right
	spb.put_u16(height)                       # rcFrame.bottom

	# strf (40 bytes BITMAPINFOHEADER)
	spb.put_data("strf".to_ascii_buffer())
	spb.put_u32(40)
	spb.put_u32(40)                           # biSize
	spb.put_u32(width)                        # biWidth
	spb.put_u32(height)                       # biHeight
	spb.put_u16(1)                            # biPlanes
	spb.put_u16(24)                           # biBitCount
	spb.put_data("MJPG".to_ascii_buffer())    # biCompression
	spb.put_u32(width * height * 3)           # biSizeImage
	spb.put_u32(0)                            # biXPelsPerMeter
	spb.put_u32(0)                            # biYPelsPerMeter
	spb.put_u32(0)                            # biClrUsed
	spb.put_u32(0)                            # biClrImportant

	# LIST movi
	spb.put_data("LIST".to_ascii_buffer())
	spb.put_u32(movi_payload_size)
	spb.put_data("movi".to_ascii_buffer())

	var offsets := PackedInt32Array()
	offsets.resize(frame_count)
	var rel_offset: int = 4 # Offset from start of "movi" FourCC

	for i in range(frame_count):
		var jf: PackedByteArray = jpeg_frames[i]
		var sz: int = jf.size()
		offsets[i] = rel_offset
		spb.put_data("00dc".to_ascii_buffer())
		spb.put_u32(sz)
		spb.put_data(jf)
		if (sz & 1) == 1:
			spb.put_u8(0)
			rel_offset += 8 + sz + 1
		else:
			rel_offset += 8 + sz

	# idx1
	spb.put_data("idx1".to_ascii_buffer())
	spb.put_u32(idx1_payload_size)
	for i in range(frame_count):
		spb.put_data("00dc".to_ascii_buffer())
		spb.put_u32(0x10) # AVIIF_KEYFRAME
		spb.put_u32(offsets[i])
		spb.put_u32(jpeg_frames[i].size())

	return spb.data_array
