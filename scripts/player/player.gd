extends CharacterBody3D

# ============================================
# HAREKET AYARLARI - MARIO TARZI GAME JUICE
# ============================================

# Hız ayarları
@export_group("Hareket")
@export var walk_speed := 3.0             # Yavaş yürüme hızı
@export var run_speed := 7.0              # Normal koşu hızı
@export var sprint_speed := 14.0          # Sprint hızı (2x fark)
@export var crouch_speed := 2.0           # Crouch yürüme hızı
@export var run_acceleration_start := 15.0  # Koşu başlangıç ivmesi (yavaş başlangıç)
@export var run_acceleration_max := 50.0   # Koşu maksimum ivmesi (tam hızdayken)
@export var sprint_acceleration := 35.0   # Sprint ivmesi (hızlı ama hissedilir)
@export var deceleration := 60.0          # Durma ivmesi (hızlı durma)
@export var air_acceleration := 25.0      # Havada kontrol
@export var turn_speed := 20.0            # Dönüş hızı (hızlı dönüş)
@export var walk_threshold := 0.5         # Analog stick walk/run eşiği

# Zıplama ayarları
@export_group("Zıplama")
@export var jump_velocity := 12.0         # Daha yüksek zıplama
@export var jump_cut_multiplier := 0.4    # Tuşu bırakınca zıplama kesilir
@export var coyote_time := 0.15           # Platformdan düştükten sonra zıplama süresi
@export var jump_buffer_time := 0.1       # Yere değmeden önce zıplama tuşu buffer
@export var gravity_scale := 2.5          # Normal yerçekimi çarpanı
@export var fall_gravity_scale := 3.5     # Düşerken daha hızlı

# Kamera ayarları
@export_group("Kamera")
@export var mouse_sensitivity := 0.003
@export var camera_min_pitch := -60.0
@export var camera_max_pitch := 60.0

# Geçiş ayarları
@export_group("Animasyon")
@export var blend_time := 0.25  # AnimationTree state geçiş süresi
@export var animation_source_path: String = ""  # Animasyon kaynağı (boşsa model'den alır)
@export var sprint_animation_speed := 1.3  # Sprint animasyonu hız çarpanı
@export var run_animation_start_speed := 1.5  # Run animasyonu başlangıç hızı (hızlanırken hızlı)
@export var run_animation_normal_speed := 1.0  # Run animasyonu normal hız (tam hızdayken)
@export var run_animation_accel_threshold := 0.3  # Hızlanma eşiği
@export var jump_animation_speed := 1.5  # Jump animasyonu hız çarpanı
@export var idle_variant_delay := 10.0  # Idle varyant animasyonları için bekleme süresi (saniye)
@export var animation_blend_time := 0.25  # Animasyonlar arası geçiş süresi (blending)

# Model ayarları
@export_group("Model")
@export_file("*.glb", "*.fbx", "*.gltf") var character_model_path: String = ""  # Karakter modeli

# Yerçekimi
var base_gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

# Node referansları
@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var anim_player: AnimationPlayer = $AnimationPlayer
@onready var anim_tree: AnimationTree = $AnimationTree
@onready var ground_raycast: RayCast3D = $GroundRayCast

# Model referansı (ilk Node3D child'ı otomatik bulunur veya HeroModel kullanılır)
var model: Node3D = null

# Model içindeki orijinal AnimationPlayer
var source_animation_player: AnimationPlayer = null

# Harici animasyon kaynağı
var external_anim_source: Node = null

# State machine
var state_machine: AnimationNodeStateMachinePlayback = null

# Durum değişkenleri
var is_running := false
var is_jumping := false
var is_crouching := false
var was_in_air := false
var current_state := ""
var available_animations: Array[String] = []
var previous_velocity := Vector3.ZERO  # Önceki frame'in hızı (hızlanma hesaplamak için)
var input_magnitude := 0.0  # Analog input büyüklüğü (0-1)
var is_near_ground := false  # Yere yakın mı (RayCast ile)

# Idle varyant sistemi
var idle_timer := 0.0
var idle_variant_animations := ["idle1", "idle2", "idle3", "idle4"]
var is_playing_idle_variant := false
var last_idle_variant := ""  # Son oynatılan idle varyantı (aynısını tekrar seçmemek için)

# Game Juice değişkenleri
var coyote_timer := 0.0
var jump_buffer_timer := 0.0
var was_on_floor := true
var jump_held := false

# Squash & Stretch
var model_scale_target := Vector3.ONE
var landing_squash := Vector3(1.3, 0.7, 1.3)
var jump_stretch := Vector3(0.8, 1.2, 0.8)

# Loop olması gereken animasyonlar
var looping_animations := [
	"idle", "idle1", "idle2", "idle3", "idle4",
	"walk", "run", "sprint",
	"crouch", "crouch walk",
	"fall idle"  # Havada düşerken loop
]

# Animasyon eşleştirmeleri
var anim_map := {}

# Dinamik kamera sistemi
var active_camera_zone = null
var target_spring_arm_length := 9.0
var target_camera_pitch := -0.25
var target_camera_fov := 65.0
var target_camera_offset := Vector3(0, 0.5, 0)
var target_camera_pivot_yaw := 0.0  # CameraPivot'un Y rotasyonu
var camera_transition_speed := 2.0

# Başlangıç kamera ayarları (oyun başladığında player.tscn'den alınır)
var default_spring_arm_length := 9.0
var default_camera_pitch := -0.25
var default_camera_fov := 65.0
var default_camera_offset := Vector3(0, 0.5, 0)
var default_camera_pivot_yaw := 0.0

func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	
	# Bir frame bekle ki tüm node'lar ve transform'lar tam yüklensin
	await get_tree().process_frame
	
	# Başlangıç kamera ayarlarını kaydet (player.tscn'deki başlangıç değerleri)
	_save_initial_camera_settings()
	
	# Hedef değerleri başlangıç ayarlarına eşitle
	target_spring_arm_length = default_spring_arm_length
	target_camera_pitch = default_camera_pitch
	target_camera_fov = default_camera_fov
	target_camera_offset = default_camera_offset
	target_camera_pivot_yaw = default_camera_pivot_yaw
	
	# Kamera bölgelerini dinle
	_setup_camera_zones()
	
	# Dinamik model yükleme (eğer path belirtilmişse)
	if character_model_path != "":
		_load_character_model(character_model_path)
	else:
		# Mevcut model'i bul (HeroModel veya ilk uygun child)
		_find_model()

func _save_initial_camera_settings() -> void:
	# Oyun başladığındaki kamera ayarlarını kaydet
	default_spring_arm_length = spring_arm.spring_length
	default_camera_pitch = camera_pivot.rotation.x
	default_camera_fov = camera.fov
	default_camera_offset = camera_pivot.position
	default_camera_pivot_yaw = camera_pivot.rotation.y  # CameraPivot'un Y rotasyonunu kaydet

func _load_character_model(path: String) -> void:
	# Eski modeli kaldır (HeroModel veya CharacterModel)
	for old_name in ["HeroModel", "CharacterModel"]:
		if has_node(old_name):
			var old_model = get_node(old_name)
			remove_child(old_model)
			old_model.queue_free()
	
	# Yeni modeli yükle
	var scene = ResourceLoader.load(path) as PackedScene
	if scene:
		model = scene.instantiate()
		model.name = "CharacterModel"
		add_child(model)
		move_child(model, 1)
	else:
		push_error("Model yüklenemedi: " + path)
		_find_model()
	
	# Animasyon kaynağını bul
	if animation_source_path != "":
		var source_scene = load(animation_source_path)
		if source_scene:
			external_anim_source = source_scene.instantiate()
			add_child(external_anim_source)
			external_anim_source.visible = false
			_find_animation_player(external_anim_source)
	else:
		_find_animation_player(model)
	
	if source_animation_player:
		_setup_animations()
		_setup_animation_tree()
		source_animation_player.stop()
	else:
		push_warning("AnimationPlayer bulunamadı!")

func _find_model() -> void:
	# Önce HeroModel'i dene
	if has_node("HeroModel"):
		model = get_node("HeroModel")
		return
	
	# Sonra herhangi bir isimle model ara
	for child in get_children():
		if child is Node3D and child.name != "CameraPivot" and child.name != "CollisionShape3D":
			if not (child is AnimationPlayer) and not (child is AnimationTree):
				model = child
				return

func _setup_animations() -> void:
	var anim_list := source_animation_player.get_animation_list()
	var lib := AnimationLibrary.new()
	
	for anim_name in anim_list:
		available_animations.append(anim_name)
		var anim: Animation = source_animation_player.get_animation(anim_name)
		if anim:
			var new_anim := anim.duplicate() as Animation
			
			if external_anim_source:
				_retarget_animation(new_anim)
			
			if _should_loop(anim_name):
				new_anim.loop_mode = Animation.LOOP_LINEAR
			else:
				new_anim.loop_mode = Animation.LOOP_NONE
			
			lib.add_animation(anim_name, new_anim)
	
	anim_player.add_animation_library("", lib)
	anim_player.root_node = anim_player.get_path_to(model)

func _retarget_animation(anim: Animation) -> void:
	var target_skeleton_path := _find_skeleton_path(model)
	
	for i in range(anim.get_track_count()):
		var path := anim.track_get_path(i)
		var path_str := String(path)
		
		var bone_property := ""
		var colon_idx := path_str.find(":")
		if colon_idx != -1:
			bone_property = path_str.substr(colon_idx)
		
		var new_path := target_skeleton_path + bone_property
		anim.track_set_path(i, NodePath(new_path))

func _find_skeleton_node(node: Node) -> Skeleton3D:
	if node == null:
		return null
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var result := _find_skeleton_node(child)
		if result:
			return result
	return null

func _find_skeleton_path(node: Node, current_path: String = "") -> String:
	if node == null:
		return ""
	
	for child in node.get_children():
		if child is Skeleton3D:
			if current_path != "":
				return current_path + child.name
			else:
				return child.name
		
		var child_path := current_path + child.name + "/"
		var result := _find_skeleton_path(child, child_path)
		if result != "":
			return result
	
	return ""

func _should_loop(anim_name: String) -> bool:
	var lower := anim_name.to_lower()
	for loop_anim in looping_animations:
		if lower.contains(loop_anim) or lower == loop_anim:
			return true
	return false

func _setup_animation_tree() -> void:
	var state_machine_node := AnimationNodeStateMachine.new()
	
	# CoolRetro animasyonlarını bul
	var idle_anim := _find_animation("idle")
	var idle1_anim := _find_animation("idle1")
	var idle2_anim := _find_animation("idle2")
	var idle3_anim := _find_animation("idle3")
	var idle4_anim := _find_animation("idle4")
	var walk_anim := _find_animation("walk")
	var run_anim := _find_animation("run")
	var sprint_anim := _find_animation("sprint")
	var jump_anim := _find_animation("jump")  # Sprint zıplaması için
	var jump_up_2_anim := _find_animation("jump up 2")  # Normal zıplama
	var fall_idle_anim := _find_animation("fall idle")  # Havada düşerken
	var jump_down_2_anim := _find_animation("jump down 2")  # Yere iniş
	var crouch_anim := _find_animation("crouch")
	var crouch_walk_anim := _find_animation("crouch walk")
	
	# Idle animasyonları
	if idle_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = idle_anim
		state_machine_node.add_node("idle", node)
		anim_map["idle"] = idle_anim
	
	if idle1_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = idle1_anim
		state_machine_node.add_node("idle1", node)
		anim_map["idle1"] = idle1_anim
	
	if idle2_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = idle2_anim
		state_machine_node.add_node("idle2", node)
		anim_map["idle2"] = idle2_anim
	
	if idle3_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = idle3_anim
		state_machine_node.add_node("idle3", node)
		anim_map["idle3"] = idle3_anim
	
	if idle4_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = idle4_anim
		state_machine_node.add_node("idle4", node)
		anim_map["idle4"] = idle4_anim
	
	# Hareket animasyonları
	if walk_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = walk_anim
		state_machine_node.add_node("walk", node)
		anim_map["walk"] = walk_anim
	
	if run_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = run_anim
		state_machine_node.add_node("run", node)
		anim_map["run"] = run_anim
	
	if sprint_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = sprint_anim
		state_machine_node.add_node("sprint", node)
		anim_map["sprint"] = sprint_anim
	
	# Zıplama animasyonları
	# jump: Sprint zıplaması için
	if jump_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = jump_anim
		state_machine_node.add_node("jump", node)
		anim_map["jump"] = jump_anim
	
	# jump_up_2: Normal zıplama başlangıcı
	if jump_up_2_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = jump_up_2_anim
		state_machine_node.add_node("jump_up_2", node)
		anim_map["jump_up_2"] = jump_up_2_anim
	
	# fall_idle: Havada düşerken (loop)
	if fall_idle_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = fall_idle_anim
		state_machine_node.add_node("fall_idle", node)
		anim_map["fall_idle"] = fall_idle_anim
	
	# jump_down_2: Yere iniş
	if jump_down_2_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = jump_down_2_anim
		state_machine_node.add_node("jump_down_2", node)
		anim_map["jump_down_2"] = jump_down_2_anim
	
	# Crouch animasyonları
	if crouch_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = crouch_anim
		state_machine_node.add_node("crouch", node)
		anim_map["crouch"] = crouch_anim
	
	if crouch_walk_anim != "":
		var node := AnimationNodeAnimation.new()
		node.animation = crouch_walk_anim
		state_machine_node.add_node("crouch_walk", node)
		anim_map["crouch_walk"] = crouch_walk_anim
	
	# Hareket geçişleri
	_add_transition(state_machine_node, "idle", "walk", blend_time)
	_add_transition(state_machine_node, "walk", "idle", blend_time)
	_add_transition(state_machine_node, "idle", "run", blend_time)
	_add_transition(state_machine_node, "run", "idle", blend_time)
	_add_transition(state_machine_node, "idle", "sprint", blend_time)
	_add_transition(state_machine_node, "sprint", "idle", blend_time)
	_add_transition(state_machine_node, "walk", "run", blend_time * 0.5)
	_add_transition(state_machine_node, "run", "walk", blend_time * 0.5)
	_add_transition(state_machine_node, "run", "sprint", blend_time * 0.5)
	_add_transition(state_machine_node, "sprint", "run", blend_time * 0.5)
	_add_transition(state_machine_node, "walk", "sprint", blend_time)
	_add_transition(state_machine_node, "sprint", "walk", blend_time)
	
	# Normal zıplama geçişleri: jump_up_2 -> fall_idle -> jump_down_2
	_add_transition(state_machine_node, "idle", "jump_up_2", 0.05)
	_add_transition(state_machine_node, "walk", "jump_up_2", 0.05)
	_add_transition(state_machine_node, "run", "jump_up_2", 0.05)
	_add_transition(state_machine_node, "jump_up_2", "fall_idle", 0.15)
	_add_transition(state_machine_node, "fall_idle", "jump_down_2", 0.1)
	_add_transition(state_machine_node, "jump_down_2", "idle", 0.08)
	_add_transition(state_machine_node, "jump_down_2", "walk", 0.08)
	_add_transition(state_machine_node, "jump_down_2", "run", 0.08)
	_add_transition(state_machine_node, "jump_down_2", "sprint", 0.08)
	_add_transition(state_machine_node, "jump_up_2", "idle", 0.1)
	_add_transition(state_machine_node, "jump_up_2", "walk", 0.1)
	_add_transition(state_machine_node, "jump_up_2", "run", 0.1)
	_add_transition(state_machine_node, "fall_idle", "idle", 0.1)
	_add_transition(state_machine_node, "fall_idle", "walk", 0.1)
	_add_transition(state_machine_node, "fall_idle", "run", 0.1)
	
	# Sprint zıplama geçişleri: jump (özel animasyon)
	_add_transition(state_machine_node, "sprint", "jump", 0.05)
	_add_transition(state_machine_node, "jump", "fall_idle", 0.15)
	_add_transition(state_machine_node, "jump", "jump_down_2", 0.1)
	_add_transition(state_machine_node, "jump", "idle", 0.1)
	_add_transition(state_machine_node, "jump", "walk", 0.1)
	_add_transition(state_machine_node, "jump", "run", 0.1)
	_add_transition(state_machine_node, "jump", "sprint", 0.1)
	
	# Crouch geçişleri
	_add_transition(state_machine_node, "idle", "crouch", blend_time)
	_add_transition(state_machine_node, "crouch", "idle", blend_time)
	_add_transition(state_machine_node, "crouch", "crouch_walk", blend_time * 0.5)
	_add_transition(state_machine_node, "crouch_walk", "crouch", blend_time * 0.5)
	_add_transition(state_machine_node, "crouch_walk", "walk", blend_time)
	_add_transition(state_machine_node, "walk", "crouch_walk", blend_time)
	_add_transition(state_machine_node, "crouch", "jump_up_2", 0.05)
	_add_transition(state_machine_node, "crouch_walk", "jump_up_2", 0.05)
	
	anim_tree.anim_player = anim_tree.get_path_to(anim_player)
	anim_tree.tree_root = state_machine_node
	anim_tree.active = true
	
	state_machine = anim_tree.get("parameters/playback")
	
	if idle_anim != "":
		state_machine.travel("idle")
		current_state = "idle"

func _add_transition(sm: AnimationNodeStateMachine, from: String, to: String, time: float) -> void:
	if sm.has_node(from) and sm.has_node(to):
		var t := AnimationNodeStateMachineTransition.new()
		t.xfade_time = time
		sm.add_transition(from, to, t)

func _find_animation(search_name: String) -> String:
	var search_lower := search_name.to_lower()
	for anim in available_animations:
		if anim.to_lower() == search_lower:
			return anim
	for anim in available_animations:
		if anim.to_lower().contains(search_lower):
			return anim
	return ""

func _find_animation_player(node: Node) -> void:
	if node is AnimationPlayer:
		source_animation_player = node
		return
	for child in node.get_children():
		_find_animation_player(child)
		if source_animation_player:
			return

func _input(event: InputEvent) -> void:
	# Kamera bölgesindeyken mouse kontrolünü devre dışı bırak
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if not active_camera_zone:
			# Sadece bölge dışındayken mouse kontrolü aktif
			# Sadece kamerayı döndür, karakteri döndürme
			
			# Önce CameraPivot'u Y ekseninde döndür (yatay dönüş - yaw)
			# Bu şekilde SpringArm ve Camera birlikte döner
			camera_pivot.rotate_y(event.relative.x * mouse_sensitivity * -1.0)
			
			# Sonra CameraPivot'u X ekseninde döndür (dikey dönüş - pitch)
			# Local space kullan ki pitch her zaman doğru çalışsın
			var pitch_delta = event.relative.y * mouse_sensitivity * -1.0
			var new_pitch = camera_pivot.rotation.x + pitch_delta
			camera_pivot.rotation.x = clamp(
				new_pitch,
				deg_to_rad(camera_min_pitch),
				deg_to_rad(camera_max_pitch)
			)
	
	if event.is_action_pressed("ui_cancel"):
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	
	if event.is_action_pressed("jump"):
		jump_buffer_timer = jump_buffer_time
		jump_held = true
	
	if event.is_action_released("jump"):
		jump_held = false
		if velocity.y > 0 and is_jumping:
			velocity.y *= jump_cut_multiplier

func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	is_running = Input.is_action_pressed("run")
	is_crouching = Input.is_action_pressed("crouch")
	input_magnitude = input_dir.length()
	
	# RayCast ile yere yakınlık kontrolü
	is_near_ground = ground_raycast.is_colliding() if ground_raycast else false
	
	if on_floor:
		coyote_timer = coyote_time
	else:
		coyote_timer -= delta
	
	if jump_buffer_timer > 0:
		jump_buffer_timer -= delta
	
	if not on_floor:
		var current_gravity := base_gravity * gravity_scale
		if velocity.y < 0:
			current_gravity = base_gravity * fall_gravity_scale
		velocity.y -= current_gravity * delta
	
	var can_jump := coyote_timer > 0 or on_floor
	var want_jump := jump_buffer_timer > 0
	
	# Zıplama (yerden)
	if want_jump and can_jump and not is_jumping:
		velocity.y = jump_velocity
		is_jumping = true
		coyote_timer = 0
		jump_buffer_timer = 0
		# Sprint ile zıplarken "jump", normal zıplamada "jump_up_2"
		if is_running:
			_change_state("jump")
		else:
			_change_state("jump_up_2")
		model_scale_target = jump_stretch
	
	if not on_floor:
		was_in_air = true
		# jump_up_2 animasyonu bittikten sonra fall_idle'a geç
		if velocity.y < 0 and current_state == "jump_up_2":
			_change_state("fall_idle")
		# Sprint zıplamasında da düşerken fall_idle'a geç
		elif velocity.y < -1.0 and current_state == "jump":
			_change_state("fall_idle")
		# Platformdan düşerken de fall_idle kullan
		elif velocity.y < -3.0 and current_state not in ["jump_up_2", "jump", "fall_idle", "jump_down_2"]:
			_change_state("fall_idle")
		# Yere yaklaşınca jump_down_2'ye geç
		if is_near_ground and velocity.y < 0 and current_state == "fall_idle":
			_change_state("jump_down_2")
	
	if on_floor and was_in_air:
		was_in_air = false
		is_jumping = false
		model_scale_target = landing_squash
		
		# Yere iniş sonrası animasyon kontrolü
		if input_magnitude > 0.1:
			_determine_movement_state(input_magnitude)
		else:
			_change_state("idle")
			idle_timer = 0.0
			is_playing_idle_variant = false
	
	was_on_floor = on_floor
	
	# Kameraya göre hareket yönü hesapla (kamera açısı değişse bile doğru çalışır)
	var direction := _get_camera_relative_direction(input_dir)
	
	# Hedef hız hesapla
	var target_speed: float
	if is_crouching:
		target_speed = crouch_speed
	elif is_running:
		target_speed = sprint_speed
	elif input_magnitude < walk_threshold:
		target_speed = walk_speed
	else:
		target_speed = run_speed
	
	# Dinamik ivme: Başlangıçta yavaş, hızlandıkça artar (Mario tarzı)
	var ground_accel: float
	if is_running:
		ground_accel = sprint_acceleration
	elif is_crouching:
		ground_accel = run_acceleration_max * 0.5  # Crouch'ta daha yavaş ivme
	else:
		# Run ivmesi: Hız yüzdesine göre dinamik
		var current_horizontal_velocity = Vector2(velocity.x, velocity.z).length()
		var speed_percentage = clamp(current_horizontal_velocity / run_speed, 0.0, 1.0)
		# Başlangıçta yavaş (run_acceleration_start), tam hızdayken hızlı (run_acceleration_max)
		ground_accel = lerp(run_acceleration_start, run_acceleration_max, speed_percentage)
	
	var current_accel := ground_accel if on_floor else air_acceleration
	
	if direction:
		velocity.x = move_toward(velocity.x, direction.x * target_speed, current_accel * delta)
		velocity.z = move_toward(velocity.z, direction.z * target_speed, current_accel * delta)
		
		# Model null kontrolü - karakteri hareket yönüne çevir
		if model:
			var target_rotation := atan2(direction.x, direction.z)
			model.rotation.y = lerp_angle(model.rotation.y, target_rotation, turn_speed * delta)
		
		if on_floor and not is_jumping:
			_determine_movement_state(input_magnitude)
			idle_timer = 0.0
			is_playing_idle_variant = false
	else:
		velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)
		
		if on_floor and not is_jumping:
			# Crouch kontrolü (hareket etmiyorken)
			if is_crouching:
				_change_state("crouch")
				idle_timer = 0.0
				is_playing_idle_variant = false
			# Idle varyant sistemi
			elif current_state == "idle" and not is_playing_idle_variant:
				idle_timer += delta
				if idle_timer >= idle_variant_delay:
					_play_random_idle_variant()
			elif current_state == "crouch" and not is_crouching:
				# Crouch'tan çıkış
				_change_state("idle")
				idle_timer = 0.0
			elif not is_playing_idle_variant and current_state != "crouch":
				_change_state("idle")
				idle_timer = 0.0
	
	move_and_slide()
	
	# Model null kontrolü - model henüz yüklenmemiş olabilir
	if model:
		model.scale = model.scale.lerp(model_scale_target, 15.0 * delta)
		model_scale_target = model_scale_target.lerp(Vector3.ONE, 8.0 * delta)
	
	# Run animasyonu için dinamik hız ayarı (Mario tarzı)
	_update_run_animation_speed(delta)
	
	# Dinamik kamera güncellemesi
	_update_camera(delta)

func _change_state(new_state: String) -> void:
	if state_machine and current_state != new_state:
		var old_state = current_state
		current_state = new_state
		
		# Idle varyant oynatılıyorsa ve başka state'e geçiliyorsa iptal et
		if is_playing_idle_variant:
			_cancel_idle_variant()
		
		# Animasyon hızı kontrolü gereken state'ler
		var needs_speed_control: bool = new_state in ["sprint", "run", "walk", "jump"]
		var old_needed_speed_control: bool = old_state in ["sprint", "run", "walk", "jump"]
		
		if needs_speed_control and anim_map.has(new_state):
			# Hız kontrolü gereken state'ler için AnimationTree'yi devre dışı bırak
			anim_tree.active = false
			anim_player.play(anim_map[new_state], animation_blend_time)
			
			if new_state == "sprint":
				anim_player.speed_scale = sprint_animation_speed
			elif new_state == "run":
				anim_player.speed_scale = run_animation_start_speed
				previous_velocity = Vector3.ZERO
			elif new_state == "jump":
				anim_player.speed_scale = jump_animation_speed
			else:
				anim_player.speed_scale = 1.0
		elif old_needed_speed_control and not needs_speed_control:
			# Hız kontrolü gereken state'den çıkıldığında AnimationTree'yi tekrar aktif et
			anim_tree.active = true
			anim_player.speed_scale = 1.0
			if state_machine:
				state_machine.travel(new_state)
		else:
			# Normal state geçişi - AnimationTree kullan
			if state_machine:
				state_machine.travel(new_state)

# Hareket durumunu belirle (walk/run/sprint/crouch)
func _determine_movement_state(magnitude: float) -> void:
	if is_crouching:
		if magnitude > 0.1:
			_change_state("crouch_walk")
		else:
			_change_state("crouch")
	elif is_running:
		_change_state("sprint")
	elif magnitude < walk_threshold:
		_change_state("walk")
	else:
		_change_state("run")

# Rastgele idle varyant animasyonu oynat
func _play_random_idle_variant() -> void:
	var available_variants: Array[String] = []
	for variant in idle_variant_animations:
		if anim_map.has(variant) and variant != last_idle_variant:
			available_variants.append(variant)
	
	# Eğer sadece bir varyant varsa ve o da son oynatılansa, yine de onu seç
	if available_variants.size() == 0:
		for variant in idle_variant_animations:
			if anim_map.has(variant):
				available_variants.append(variant)
	
	if available_variants.size() > 0:
		var random_variant = available_variants[randi() % available_variants.size()]
		last_idle_variant = random_variant  # Son oynatılanı kaydet
		is_playing_idle_variant = true
		
		# AnimationTree'yi devre dışı bırak ve varyant animasyonu yumuşak geçişle oynat
		anim_tree.active = false
		anim_player.play(anim_map[random_variant], animation_blend_time)
		
		# Animasyon bittiğinde idle'a dön
		if not anim_player.animation_finished.is_connected(_on_idle_variant_finished):
			anim_player.animation_finished.connect(_on_idle_variant_finished)
	else:
		idle_timer = 0.0

func _on_idle_variant_finished(_anim_name: String) -> void:
	if is_playing_idle_variant:
		is_playing_idle_variant = false
		idle_timer = 0.0
		anim_tree.active = true
		if state_machine and anim_map.has("idle"):
			state_machine.travel("idle")
			current_state = "idle"

# Idle varyant animasyonunu iptal et (zıplama vs için)
func _cancel_idle_variant() -> void:
	if is_playing_idle_variant:
		is_playing_idle_variant = false
		idle_timer = 0.0
		anim_tree.active = true

# ============================================
# KAMERA BAZLI HAREKET
# ============================================

func _get_camera_relative_direction(input_dir: Vector2) -> Vector3:
	# Kameranın forward ve right vektörlerini al
	# SpringArm'ın transform'unu kullan (kamera SpringArm'ın child'ı)
	var camera_forward = -spring_arm.global_transform.basis.z
	var camera_right = spring_arm.global_transform.basis.x
	
	# Y eksenini sıfırla (sadece yatay hareket)
	camera_forward.y = 0
	camera_right.y = 0
	camera_forward = camera_forward.normalized()
	camera_right = camera_right.normalized()
	
	# Input'a göre hareket yönünü hesapla
	# input_dir.y: -1 = ileri (W), +1 = geri (S)
	# input_dir.x: -1 = sol (A), +1 = sağ (D)
	var direction = (camera_forward * -input_dir.y + camera_right * input_dir.x).normalized()
	
	return direction

# ============================================
# DİNAMİK ANİMASYON HIZI (Mario Tarzı)
# ============================================

func _update_run_animation_speed(delta: float) -> void:
	# Run state'indeyken animasyon hızını karakter hızlanmasına göre ayarla (Mario tarzı)
	# Her durumda kontrol et - eğer run state'indeysek AnimationTree'yi devre dışı bırak
	if current_state == "run":
		# AnimationTree aktifse devre dışı bırak ve run animasyonunu başlat
		if anim_tree.active:
			anim_tree.active = false
			if anim_map.has("run"):
				anim_player.play(anim_map["run"])
				# Başlangıç hızını yüksek başlat (hızlanırken hızlı)
				anim_player.speed_scale = run_animation_start_speed
		
		# Karakterin mevcut hızını al (yatay hız)
		var horizontal_velocity = Vector2(velocity.x, velocity.z).length()
		var previous_horizontal_velocity = Vector2(previous_velocity.x, previous_velocity.z).length()
		
		# Hızlanma miktarını hesapla (pozitif = hızlanıyor, negatif = yavaşlıyor)
		var acceleration = horizontal_velocity - previous_horizontal_velocity
		
		# Hız yüzdesini hesapla (0 = duruyor, 1 = tam hız)
		var speed_percentage = clamp(horizontal_velocity / run_speed, 0.0, 1.0)
		
		# Animasyon hızını belirle:
		# - Hızlanıyorsa (acceleration > threshold): Başlangıç hızı (hızlı)
		# - Tam hızdayken (speed_percentage > 0.9): Normal hız
		# - Arada: Lerp ile geçiş
		var target_anim_speed: float
		if acceleration > run_animation_accel_threshold:
			# Hızlanıyor - animasyon hızlı
			target_anim_speed = run_animation_start_speed
		elif speed_percentage > 0.9:
			# Tam hızda - animasyon normal
			target_anim_speed = run_animation_normal_speed
		else:
			# Arada - hıza göre lerp
			target_anim_speed = lerp(run_animation_start_speed, run_animation_normal_speed, speed_percentage)
		
		# Smooth geçiş ile animasyon hızını güncelle
		anim_player.speed_scale = lerp(anim_player.speed_scale, target_anim_speed, 12.0 * delta)
		
		# Önceki hızı kaydet (bir sonraki frame için)
		previous_velocity = velocity
		
		print(anim_player.speed_scale)

# ============================================
# DİNAMİK KAMERA SİSTEMİ
# ============================================

func _setup_camera_zones() -> void:
	# Sahnedeki tüm CameraZone'ları bul ve sinyallerini bağla
	# Not: _ready()'de çağrıldığı için bir frame bekle
	await get_tree().process_frame
	
	var camera_zones = get_tree().get_nodes_in_group("camera_zones")
	for zone in camera_zones:
		if zone.has_signal("camera_zone_entered"):
			if not zone.camera_zone_entered.is_connected(_on_camera_zone_entered):
				zone.camera_zone_entered.connect(_on_camera_zone_entered)
		if zone.has_signal("camera_zone_exited"):
			if not zone.camera_zone_exited.is_connected(_on_camera_zone_exited):
				zone.camera_zone_exited.connect(_on_camera_zone_exited)

func _on_camera_zone_entered(zone) -> void:
	active_camera_zone = zone
	target_spring_arm_length = zone.spring_arm_length
	target_camera_pitch = zone.camera_pitch
	target_camera_fov = zone.camera_fov
	target_camera_offset = zone.camera_offset
	target_camera_pivot_yaw = zone.spring_arm_yaw  # CameraPivot'un Y rotasyonu
	camera_transition_speed = zone.transition_speed
	print("📹 Kamera bölgesine girildi! SpringArm: ", target_spring_arm_length, " Pitch: ", target_camera_pitch, " Yaw: ", target_camera_pivot_yaw)

func _on_camera_zone_exited(zone) -> void:
	if active_camera_zone == zone:
		active_camera_zone = null
		target_spring_arm_length = default_spring_arm_length
		target_camera_pitch = default_camera_pitch
		target_camera_fov = default_camera_fov
		target_camera_offset = default_camera_offset
		target_camera_pivot_yaw = default_camera_pivot_yaw
		camera_transition_speed = 2.0  # Varsayılan geçiş hızı

func _update_camera(delta: float) -> void:
	# SpringArm uzunluğunu smooth geçişle güncelle
	spring_arm.spring_length = lerp(spring_arm.spring_length, target_spring_arm_length, camera_transition_speed * delta)
	
	# CameraPivot Y rotasyonunu smooth geçişle güncelle (kamera bölgesindeyken)
	if active_camera_zone:
		camera_pivot.rotation.y = lerp_angle(camera_pivot.rotation.y, target_camera_pivot_yaw, camera_transition_speed * delta)
	
	# Kamera pitch'ini smooth geçişle güncelle (mouse kontrolü varsa sadece clamp)
	var current_pitch = camera_pivot.rotation.x
	if active_camera_zone:
		# Bölgedeyken pitch'i hedefe doğru lerp et (mouse kontrolü devre dışı)
		camera_pivot.rotation.x = lerp_angle(current_pitch, target_camera_pitch, camera_transition_speed * delta)
	else:
		# Bölge dışındayken mouse kontrolü aktif, sadece clamp yap
		camera_pivot.rotation.x = clamp(
			camera_pivot.rotation.x,
			deg_to_rad(camera_min_pitch),
			deg_to_rad(camera_max_pitch)
		)
	
	# FOV'u smooth geçişle güncelle
	camera.fov = lerp(camera.fov, target_camera_fov, camera_transition_speed * delta)
	
	# Kamera offset'ini smooth geçişle güncelle
	camera_pivot.position = camera_pivot.position.lerp(target_camera_offset, camera_transition_speed * delta)
