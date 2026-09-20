extends RefCounted
## 战区指挥层级：集团军→师→团逐级授权。玩家不在的战区由这里对敌作战。
## 与 tactical_formation / sector_economy / physical_cover 同构：battle 由宿主注入，
## 单独成文件才能独立压测，也不再往 regiment_battle 里堆两千行。

var battle: Node3D
# AI 正在替玩家下令的窗口：期间的选择集是临时换出去的，HUD 与征调必须让路。
var applying := false
var stats := {"budget_hits": 0, "orders": 0, "planned": 0}


func reconcile() -> void:
	pass


func step(_dt: float) -> void:
	pass
