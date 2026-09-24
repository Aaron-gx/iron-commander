class_name RankClient
extends Node
## 天梯匹配客户端：封装 `策划书 10 §5.2` 的四个云端端点。
##
## 客户端只负责「排队 / 轮询 / 上报 / 查询」；对局本体仍走 P2P 主机（锁步），
## 服务器不承担任何对局计算。

signal request_done(kind: String, data: Dictionary)
signal request_failed(kind: String, error: String)

const DEVICE_FILE := "user://device_id.txt"

var base_url := "http://127.0.0.1:8000"
var device_id := ""
var player_name := "指挥官"

## 测试注入点：若有效，则请求由该回调处理（(kind, method, path, body) -> Dictionary），
## 用于 headless 验收；生产路径始终走真实 HTTPRequest。
var mock_transport: Callable = Callable()

var _http: HTTPRequest
var _busy := false


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 8.0
	add_child(_http)
	if device_id == "":
		device_id = _load_device_id()


func _load_device_id() -> String:
	if FileAccess.file_exists(DEVICE_FILE):
		var f := FileAccess.open(DEVICE_FILE, FileAccess.READ)
		if f != null:
			var s := f.get_as_text().strip_edges()
			f.close()
			if s != "":
				return s
	var id := "dev-%08x" % (randi() % 0x7FFFFFFF)
	DirAccess.make_dir_recursive_absolute("user://")
	var w := FileAccess.open(DEVICE_FILE, FileAccess.WRITE)
	if w != null:
		w.store_string(id)
		w.close()
	return id


func _request(kind: String, method: int, path: String, body: Dictionary) -> void:
	if _busy:
		request_failed.emit(kind, "上一个请求尚未完成")
		return
	if mock_transport.is_valid():
		var data: Dictionary = mock_transport.call(kind, method, path, body)
		if data.has("detail"):
			request_failed.emit(kind, String(data["detail"]))
		else:
			request_done.emit(kind, data)
		return
	_busy = true
	var url := base_url + path
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := _http.request(url, headers, method, JSON.stringify(body) if method == HTTPClient.METHOD_POST else "")
	if err != OK:
		_busy = false
		request_failed.emit(kind, "HTTP 请求发起失败：%d" % err)
		return
	var result: Array = await _http.request_completed
	var hr: int = result[0]
	var code: int = result[1]
	var raw: PackedByteArray = result[3]
	_busy = false
	if hr != HTTPRequest.RESULT_SUCCESS:
		request_failed.emit(kind, "网络错误（云端不可达）：%d" % hr)
		return
	var txt := raw.get_string_from_utf8()
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		request_failed.emit(kind, "响应格式错误（HTTP %d）" % code)
		return
	var data: Dictionary = parsed
	if code >= 400:
		request_failed.emit(kind, String(data.get("detail", "HTTP %d" % code)))
		return
	request_done.emit(kind, data)


# ==================== 端点 ====================

## 进入匹配池。
func queue_match() -> void:
	_request("queue", HTTPClient.METHOD_POST, "/api/v1/rank/queue",
		{"device_id": device_id, "name": player_name})


## 轮询撮合结果。
func poll_match() -> void:
	_request("poll", HTTPClient.METHOD_POST, "/api/v1/rank/poll",
		{"device_id": device_id})


## 上报对局结果。
func report_result(room_id: String, result: String, duration: int) -> void:
	_request("report", HTTPClient.METHOD_POST, "/api/v1/rank/report",
		{"device_id": device_id, "room_id": room_id, "result": result, "duration": duration})


## 查询段位与战绩。
func fetch_profile() -> void:
	_request("profile", HTTPClient.METHOD_GET,
		"/api/v1/rank/profile?device_id=%s" % device_id, {})
