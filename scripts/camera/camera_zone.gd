extends Area3D

# ============================================
# KAMERA BÖLGESİ - Super Mario Odyssey Tarzı
# ============================================

# Kamera ayarları (bu bölgeye girildiğinde uygulanır)
@export_group("Kamera Ayarları")
@export var spring_arm_length := 9.0
@export var camera_pitch := -0.25  # Radyan cinsinden (negatif = yukarı bak)
@export var camera_fov := 65.0
@export var camera_offset := Vector3(0, 0.5, 0)  # Kamera pivot offset
@export var spring_arm_yaw := 0.0  # SpringArm Y rotasyonu (radyan) - 0 = arkadan, PI/2 = sağdan, -PI/2 = soldan
@export var transition_speed := 2.0  # Geçiş hızı

# Varsayılan ayarlar (bölgeden çıkıldığında)
# NOT: Bu değerler kullanılmaz, player'ın başlangıç ayarları kullanılır
@export_group("Varsayılan Ayarlar (Bilgi)")
@export var info_note := "Çıkış ayarları player'ın başlangıç ayarlarından alınır"

signal camera_zone_entered(zone)
signal camera_zone_exited(zone)

var player: CharacterBody3D = null

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	
	# Area3D'yi görünmez yap (sadece trigger olarak kullan)
	monitoring = true
	monitorable = false
	
	# Collision layer/mask ayarları - tüm layer'ları algıla
	collision_layer = 0  # Bu zone collision'a katılmaz
	collision_mask = 1   # Layer 1'deki objeleri algıla (Player genelde layer 1'de)
	
	# Group'a ekle (player tarafından bulunabilmesi için)
	add_to_group("camera_zones")
	
	print("📹 CameraZone hazır: ", name, " - SpringArm: ", spring_arm_length)

func _on_body_entered(body: Node3D) -> void:
	# Herhangi bir CharacterBody3D algılandığında (Player olabilir)
	if body is CharacterBody3D:
		# Player'ı bul - name "Player" olabilir veya parent'ı Player olabilir
		var player_node = body
		
		# Eğer body'nin kendisi Player değilse, parent'a bak
		if body.name != "Player":
			var parent = body.get_parent()
			if parent and parent.name == "Player":
				player_node = parent
		
		# Player node'unu kontrol et
		if player_node.name == "Player" or player_node.get_script() != null:
			# Script kontrolü - player.gd script'i var mı?
			var script_path = player_node.get_script().resource_path if player_node.get_script() else ""
			if "player.gd" in script_path or player_node.name == "Player":
				player = player_node
				print("🎯 CameraZone: Player tespit edildi! Zone: ", name)
				camera_zone_entered.emit(self)
				return
		
		# Alternatif: Herhangi bir CharacterBody3D'yi kabul et (test için)
		print("⚠️ CameraZone: CharacterBody3D algılandı ama Player değil: ", body.name, " (Parent: ", body.get_parent().name if body.get_parent() else "none", ")")

func _on_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D and body.name == "Player":
		camera_zone_exited.emit(self)
		player = null
