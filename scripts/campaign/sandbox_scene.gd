class_name SandboxScene
extends CampaignScene
## 自由全线战区 · 24区域宏大战略沙盘推演场景

func _ready() -> void:
	GameManager.is_sandbox_campaign = true
	super._ready()
