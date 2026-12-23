extends RigidBody3D
## 第 10 集：會浮的箱子。步驟 B：加上水的阻力，水面還是當作平的。
## 重力由 RigidBody3D 自己算，我們只要加上水往上推的力。

@export var water_density := 1000.0   # 1 立方公尺的水有幾公斤
@export var gravity := 9.8            # 重力（公尺 / 秒²），和專案設定一樣
@export var box_size := 2.0           # 箱子每一邊幾公尺（要和 BoxMesh、BoxShape3D 一樣）
@export var water_drag := 20000.0     # 水的阻力：越大，越快停下來


func _physics_process(_delta: float) -> void:
	# 先假裝水面是平的，高度是 0
	var water := 0.0

	# 箱子底部比水面低多少：最少 0（在空中），最多就是整個箱子
	var bottom := global_position.y - box_size / 2.0
	var depth := clampf(water - bottom, 0.0, box_size)

	# 浮力 = 箱子擠開的水有多重
	var volume := box_size * box_size * depth
	apply_central_force(Vector3.UP * water_density * gravity * volume)

	# 水的阻力：動得越快，擋得越大力（只有泡在水裡才有）
	if depth > 0.0:
		apply_central_force(-linear_velocity * water_drag)
