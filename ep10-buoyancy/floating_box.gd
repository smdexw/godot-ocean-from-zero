extends RigidBody3D
## 第 10 集：會浮的箱子。沉得越深，水推得越大力。
## 重力由 RigidBody3D 自己算，我們只要加上水往上推的力。

@export var buoys: Node3D             # 問誰水面有多高：場景裡的 Buoys 節點
@export var water_density := 1000.0   # 1 立方公尺的水有幾公斤
@export var gravity := 9.8            # 重力（公尺 / 秒²），和專案設定一樣
@export var box_size := 2.0           # 箱子每一邊幾公尺（要和 BoxMesh、BoxShape3D 一樣）
@export var water_drag := 20000.0     # 水的阻力：越大，越快停下來

var last_water := 0.0                 # 上一次的水面高度，用來算水面動得多快


func _ready() -> void:
	last_water = buoys.water_height(global_position.x, global_position.z)


func _physics_process(delta: float) -> void:
	# 這裡的水面現在有多高
	var water: float = buoys.water_height(global_position.x, global_position.z)
	var water_speed := (water - last_water) / delta      # 水面每秒上升幾公尺
	last_water = water

	# 箱子底部比水面低多少：最少 0（在空中），最多就是整個箱子
	var bottom := global_position.y - box_size / 2.0
	var depth := clampf(water - bottom, 0.0, box_size)

	# 浮力 = 箱子擠開的水有多重
	var volume := box_size * box_size * depth
	apply_central_force(Vector3.UP * water_density * gravity * volume)

	# 水的阻力：跟水比起來動得越快，擋得越大力（只有泡在水裡才有）
	if depth > 0.0:
		var speed := linear_velocity - Vector3(0.0, water_speed, 0.0)
		apply_central_force(-speed * water_drag)
