class_name MoneyLabel
extends Label
## The player's money as a rolling counter that catches up quickly, so income visibly ticks up,
## with a small pulse on each payment.

## How quickly the counter catches up (1/s).
@export var catch_up_speed := 10.0

var _shown := 0.0
var _pulse: Tween


func _ready() -> void:
	_shown = Wallet.money
	text = Wallet.format(_shown)
	Wallet.earned.connect(_on_earned)
	Wallet.spent.connect(func(_cost: float) -> void: _shown = Wallet.money)


func _process(delta: float) -> void:
	_shown = lerpf(_shown, Wallet.money, 1.0 - exp(-catch_up_speed * delta))
	if absf(_shown - Wallet.money) < 0.005:
		_shown = Wallet.money
	text = Wallet.format(_shown)


func _on_earned(_amount: float, _world_position: Vector3) -> void:
	if _pulse != null:
		_pulse.kill()
	pivot_offset = size * Vector2(1.0, 0.5)
	scale = Vector2.ONE * 1.12
	_pulse = create_tween()
	_pulse.tween_property(self, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
