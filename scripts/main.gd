extends Node3D

# Paris Drive Mobile — first Android prototype.
# Geometry is generated locally so the APK does not depend on remote assets.

var car: Node3D
var player_wheel_nodes: Array[Node3D] = []
var player_front_wheel_nodes: Array[Node3D] = []
var camera: Camera3D
var speed := 0.0
var steering := 0.0
var throttle := false
var braking := false
var reverse_pressed := false
var nitro_pressed := false
var nitro_energy := 100.0
var nitro_active := false
var nitro_bar: ProgressBar
var nitro_label: Label
var left_pressed := false
var right_pressed := false
var touch_action_buttons: Array[Button] = []
var touch_action_names: Array[String] = []
var active_touch_actions: Dictionary = {}
var hud_speed: Label
var hud_gear: Label
var speed_bar: ProgressBar
var touch_controls: CanvasLayer
var world_environment: WorldEnvironment
var sun_light: DirectionalLight3D
var sky_material: ProceduralSkyMaterial
var day_cycle_clock := 240.0
var time_of_day_label: Label
var street_lamp_lights: Array[OmniLight3D] = []
var building_window_materials: Array[StandardMaterial3D] = []
var shopfront_materials: Array[StandardMaterial3D] = []
var quality_level := "high"
var settings_panel: PanelContainer
var traffic_cars: Array[Node3D] = []
var traffic_speeds: Array[float] = []
var traffic_current_speeds: Array[float] = []
var traffic_brake_materials: Array[StandardMaterial3D] = []
var imported_car_model: Node3D
var hud_notice: Label
var collision_cooldown := 0.0
var notice_timer := 0.0
var game_paused := false
var pause_button: Button
var camera_follow_distance := 10.5
var camera_orbit_yaw := 0.0
var camera_orbit_pitch := 0.28
var camera_touch_positions: Dictionary = {}
var rear_lights: Array[OmniLight3D] = []
var rear_lens_materials: Array[StandardMaterial3D] = []
var reverse_lights: Array[OmniLight3D] = []
var forward_headlights: Array[SpotLight3D] = []
var indicator_materials: Array[StandardMaterial3D] = []
var indicator_lights: Array[OmniLight3D] = []
var indicator_clock := 0.0
var signal_red_material: StandardMaterial3D
var signal_amber_material: StandardMaterial3D
var signal_green_material: StandardMaterial3D
var pedestrian_red_material: StandardMaterial3D
var pedestrian_green_material: StandardMaterial3D
var pedestrians: Array[Dictionary] = []
var pedestrian_walk_active := false
var signal_clock := 0.0

const ROAD_WIDTH := 18.0
const BLOCK_LENGTH := 42.0

func _ready() -> void:
	_load_settings()
	_build_environment()
	_build_city()
	_build_road_markings()
	_build_road_surface_details()
	_build_paris_street_signs()
	_build_pedestrian_signals()
	_build_pedestrians()
	_build_street_details()
	_build_night_lighting()
	_build_landmarks()
	_build_car()
	_build_vehicle_lights()
	_build_traffic()
	_build_parked_cars()
	_build_camera()
	_build_hud()
	_apply_quality()

func _input(event: InputEvent) -> void:
	# Keep driving buttons and free camera gestures on separate fingers.
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			var hit_action := false
			for i in range(touch_action_buttons.size()):
				if touch_action_buttons[i].get_global_rect().has_point(touch.position):
					active_touch_actions[touch.index] = touch_action_names[i]
					_refresh_touch_actions()
					get_viewport().set_input_as_handled()
					hit_action = true
					break
			if not hit_action:
				camera_touch_positions[touch.index] = touch.position
		else:
			if active_touch_actions.has(touch.index):
				active_touch_actions.erase(touch.index)
				_refresh_touch_actions()
				get_viewport().set_input_as_handled()
			camera_touch_positions.erase(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if camera_touch_positions.has(drag.index):
			if camera_touch_positions.size() >= 2:
				var old_points: Array = camera_touch_positions.values()
				var old_first: Vector2 = old_points[0]
				var old_second: Vector2 = old_points[1]
				var old_distance := old_first.distance_to(old_second)
				camera_touch_positions[drag.index] = drag.position
				var new_points: Array = camera_touch_positions.values()
				var new_first: Vector2 = new_points[0]
				var new_second: Vector2 = new_points[1]
				var new_distance := new_first.distance_to(new_second)
				camera_follow_distance = clampf(camera_follow_distance + (old_distance - new_distance) * 0.035, 4.0, 22.0)
			else:
				camera_touch_positions[drag.index] = drag.position
				camera_orbit_yaw -= drag.relative.x * 0.008
				camera_orbit_pitch = clampf(camera_orbit_pitch - drag.relative.y * 0.006, -0.12, 1.05)

func _refresh_touch_actions() -> void:
	throttle = active_touch_actions.values().has("gas")
	braking = active_touch_actions.values().has("brake")
	reverse_pressed = active_touch_actions.values().has("reverse")
	nitro_pressed = active_touch_actions.values().has("nitro")
	left_pressed = active_touch_actions.values().has("left")
	right_pressed = active_touch_actions.values().has("right")

func _process(delta: float) -> void:
	if game_paused:
		return
	_update_traffic_signals(delta)
	_update_pedestrians(delta)
	_update_day_night(delta)
	var steer_input := float(right_pressed) - float(left_pressed)
	steering = lerp(steering, steer_input, minf(delta * 4.0, 1.0))
	if throttle:
		nitro_active = nitro_pressed and nitro_energy > 0.0 and speed >= 0.0
		var target_speed := 58.0 if nitro_active else 44.0
		speed = move_toward(speed, target_speed, delta * (16.0 if nitro_active else 10.5))
	elif braking:
		nitro_active = false
		# Brake pedal always slows the car; reverse is a separate gear command.
		speed = move_toward(speed, 0.0, delta * 36.0)
	elif reverse_pressed:
		nitro_active = false
		# Reverse first brings forward motion to a stop, then moves backward.
		if speed > 0.0:
			speed = move_toward(speed, 0.0, delta * 30.0)
		else:
			speed = move_toward(speed, -12.0, delta * 7.5)
	else:
		nitro_active = false
		speed = move_toward(speed, 0.0, delta * 1.35)
	if nitro_active:
		nitro_energy = maxf(0.0, nitro_energy - delta * 28.0)
	else:
		nitro_energy = minf(100.0, nitro_energy + delta * 11.0)
	var steer_strength := clampf(absf(speed) / 7.0, 0.12, 1.0)
	car.rotate_y(-steering * delta * (0.18 + steer_strength * 0.72) * (1.0 if speed >= 0.0 else -1.0))
	var forward := -car.global_transform.basis.z
	car.global_position += forward * speed * delta
	car.global_position.x = clampf(car.global_position.x, -ROAD_WIDTH * 0.5 + 1.4, ROAD_WIDTH * 0.5 - 1.4)
	# Animate the player's visible wheels from actual signed vehicle speed.
	for player_wheel in player_wheel_nodes:
		if is_instance_valid(player_wheel):
			player_wheel.rotate_object_local(Vector3.UP, -speed * delta / 0.43)
	# Front wheels visibly follow the steering input, while rear wheels stay straight.
	for front_wheel in player_front_wheel_nodes:
		if is_instance_valid(front_wheel):
			front_wheel.rotation.y = steering * 0.42
	collision_cooldown = maxf(0.0, collision_cooldown - delta)
	notice_timer = maxf(0.0, notice_timer - delta)
	for i in range(traffic_cars.size()):
		var npc := traffic_cars[i]
		var cruise_speed := traffic_speeds[i]
		var target_speed := cruise_speed
		var next_signal_z := 0.0
		var distance_to_signal := INF
		# Traffic travels toward decreasing Z. Find the next junction ahead.
		for junction in range(1, 8):
			var junction_z := -float(junction) * 180.0
			var stop_line_z := junction_z + 10.0
			var distance := npc.position.z - stop_line_z
			if distance > 0.0 and distance < distance_to_signal:
				distance_to_signal = distance
				next_signal_z = stop_line_z
		# Red and amber both require traffic to stop; green allows it through.
		var signal_is_red_or_amber := signal_clock >= 9.0
		if distance_to_signal < 100.0 and signal_is_red_or_amber:
			var safe_braking_distance := (traffic_current_speeds[i] * traffic_current_speeds[i]) / 18.0 + 3.0
			if distance_to_signal <= safe_braking_distance + 12.0:
				target_speed = 0.0
		traffic_current_speeds[i] = move_toward(traffic_current_speeds[i], target_speed, 12.0 * delta)
		if i < traffic_brake_materials.size():
			var is_braking := traffic_current_speeds[i] < cruise_speed - 0.8
			traffic_brake_materials[i].emission_energy_multiplier = 2.1 if is_braking else 0.35
			traffic_brake_materials[i].albedo_color = Color(1.0,0.025,0.008) if is_braking else Color(0.42,0.018,0.012)
		var travel_distance := traffic_current_speeds[i] * delta
		# Clamp movement at the stop line so a car cannot creep through a red light.
		if signal_is_red_or_amber and distance_to_signal < 100.0 and target_speed == 0.0:
			travel_distance = minf(travel_distance, maxf(0.0, distance_to_signal - 0.5))
		npc.position.z -= travel_distance
		# Keep traffic flowing ahead and recycle cars after they pass behind.
		if npc.position.z > car.position.z + 28.0:
			npc.position.z = car.position.z - randf_range(150.0, 235.0)
			npc.position.x = -4.7 if randf() < 0.5 else 4.7
			traffic_speeds[i] = randf_range(8.0, 20.0)
			traffic_current_speeds[i] = traffic_speeds[i]
		# A close impact slows the player and briefly displays a warning.
		if collision_cooldown <= 0.0 and absf(npc.position.z - car.position.z) < 3.8 and absf(npc.position.x - car.position.x) < 2.15:
			speed = move_toward(speed, 0.0, 42.0)
			collision_cooldown = 1.1
			notice_timer = 0.9
			npc.position.z = car.position.z - 95.0
			npc.position.x = -4.7 if randf() < 0.5 else 4.7
	if is_instance_valid(hud_notice):
		hud_notice.visible = notice_timer > 0.0
	var brake_lamps_on := braking or (reverse_pressed and speed > 0.2)
	var actually_reversing := reverse_pressed and speed <= 0.2
	for rear_light in rear_lights:
		rear_light.light_energy = 3.2 if brake_lamps_on else (1.45 if actually_reversing else 0.75)
	for lens_material in rear_lens_materials:
		lens_material.emission_energy_multiplier = 2.0 if brake_lamps_on else (1.15 if actually_reversing else 0.8)
	for reverse_light in reverse_lights:
		reverse_light.light_energy = 2.4 if actually_reversing else 0.0
	_update_vehicle_indicators(delta)
	_update_camera(delta)
	if is_instance_valid(time_of_day_label):
		var game_minutes := int(fposmod(day_cycle_clock / 480.0 * 1440.0, 1440.0))
		time_of_day_label.text = "%02d:%02d" % [game_minutes / 60, game_minutes % 60]
	if is_instance_valid(hud_speed):
		hud_speed.text = "%03d" % int(absf(speed) * 3.6)
	if is_instance_valid(hud_gear):
		hud_gear.text = "R" if reverse_pressed or speed < -0.2 else ("D" if throttle or speed > 0.2 else "N")
	if is_instance_valid(speed_bar):
		speed_bar.value = clampf(absf(speed) * 3.6, 0.0, 200.0)
	if is_instance_valid(nitro_bar):
		nitro_bar.value = nitro_energy
	if is_instance_valid(nitro_label):
		nitro_label.text = "NITRO  ON" if nitro_active else "NITRO"
		nitro_label.add_theme_color_override("font_color", Color(0.25,0.85,1.0) if nitro_active else Color(0.78,0.84,0.90))

func _mat(color: Color, roughness := 0.8, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

func _box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, name := "Mesh") -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = name
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = material
	node.position = pos
	parent.add_child(node)
	return node

func _cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 16
	node.mesh = mesh
	node.material_override = material
	node.position = pos
	parent.add_child(node)
	return node

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	sky_material = ProceduralSkyMaterial.new()
	env.sky.sky_material = sky_material
	sky_material.sky_top_color = Color(0.16, 0.22, 0.34)
	sky_material.sky_horizon_color = Color(0.48, 0.52, 0.62)
	sky_material.ground_bottom_color = Color(0.08, 0.09, 0.12)
	sky_material.ground_horizon_color = Color(0.30, 0.32, 0.36)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.15
	env.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.73, 0.79)
	env.fog_density = 0.0018
	world_environment = WorldEnvironment.new()
	world_environment.environment = env
	add_child(world_environment)
	sun_light = DirectionalLight3D.new()
	var sun := sun_light
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)
	_update_day_night(0.0)

func _update_day_night(delta: float) -> void:
	# One complete Paris day/night cycle lasts eight real minutes.
	day_cycle_clock = fposmod(day_cycle_clock + delta, 480.0)
	var phase := day_cycle_clock / 480.0 * TAU
	var daylight := clampf((sin(phase - PI * 0.5) + 1.0) * 0.5, 0.0, 1.0)
	var warm_light := clampf(1.0 - absf(daylight - 0.22) / 0.22, 0.0, 1.0)
	if is_instance_valid(sun_light):
		sun_light.rotation_degrees = Vector3(lerpf(8.0, -62.0, daylight), -32.0, 0.0)
		sun_light.light_energy = lerpf(0.10, 1.35, daylight)
		sun_light.light_color = Color(1.0, 0.63, 0.40).lerp(Color(1.0, 0.96, 0.86), daylight)
	if is_instance_valid(world_environment):
		var env := world_environment.environment
		env.ambient_light_energy = lerpf(0.28, 0.72, daylight)
		env.fog_light_color = Color(0.075, 0.10, 0.17).lerp(Color(0.66, 0.73, 0.79), daylight)
		env.tonemap_exposure = lerpf(0.82, 1.15, daylight)
	var night_factor := 1.0 - daylight
	# Player headlights fade in automatically at dusk and fade out at sunrise.
	for headlamp in forward_headlights:
		if is_instance_valid(headlamp):
			headlamp.light_energy = lerpf(0.08, 2.4, night_factor)
	for street_lamp in street_lamp_lights:
		if is_instance_valid(street_lamp):
			street_lamp.light_energy = night_factor * 1.65
	for window_material in building_window_materials:
		if is_instance_valid(window_material):
			window_material.emission_energy_multiplier = night_factor * 1.15
	for shop_material in shopfront_materials:
		if is_instance_valid(shop_material):
			shop_material.emission_energy_multiplier = night_factor * 1.65
	if is_instance_valid(sky_material):
		sky_material.sky_top_color = Color(0.012, 0.022, 0.065).lerp(Color(0.20, 0.42, 0.72), daylight)
		sky_material.sky_horizon_color = Color(0.12, 0.14, 0.24).lerp(Color(0.72, 0.78, 0.84), daylight)
		sky_material.ground_bottom_color = Color(0.012, 0.016, 0.028).lerp(Color(0.28, 0.30, 0.32), daylight)
		sky_material.ground_horizon_color = Color(0.07, 0.08, 0.12).lerp(Color(0.48, 0.50, 0.48), daylight)

func _build_city() -> void:
	var asphalt := _mat(Color(0.105, 0.115, 0.13), 0.96)
	var sidewalk := _mat(Color(0.55, 0.53, 0.49))
	var lane := _mat(Color(0.88, 0.82, 0.62))
	var road := _box(self, Vector3(ROAD_WIDTH, 0.22, 1500), Vector3(0, -0.14, -700), asphalt, "Paris asphalt")
	_box(self, Vector3(ROAD_WIDTH + 7, 0.28, 1500), Vector3(0, -0.30, -700), sidewalk, "Road foundation")
	for x in [-ROAD_WIDTH * 0.5 - 1.5, ROAD_WIDTH * 0.5 + 1.5]:
		_box(self, Vector3(3, 0.32, 1500), Vector3(x, -0.08, -700), sidewalk, "Stone sidewalk")
	for z in range(-1450, 100, 18):
		_box(self, Vector3(0.16, 0.025, 7), Vector3(0, 0.0, float(z)), lane, "Lane marking")
	# Zebra crossings and lane-edge paint make the avenue read as a real street.
	for crossing_z in range(-1260, 0, 180):
		for stripe in range(9):
			_box(self, Vector3(1.25, 0.035, 4.2), Vector3(-5.0 + float(stripe) * 1.25, 0.015, float(crossing_z)), _mat(Color(0.88,0.87,0.82)), "Zebra crossing")
	for edge_x in [-8.55, 8.55]:
		_box(self, Vector3(0.12,0.03,1450), Vector3(edge_x,0.02,-700), lane, "Road edge line")
	# Parisian blocks on both sides, with mansard roofs, windows and balconies.
	for side in [-1, 1]:
		for i in range(36):
			var z := -float(i) * BLOCK_LENGTH - 12.0
			var x := float(side) * 18.0
			var h := 17.0 + float((i * 7) % 8)
			var facade := _mat([Color(0.72,0.66,0.56), Color(0.78,0.72,0.62), Color(0.64,0.60,0.54)][i % 3])
			var building := Node3D.new()
			building.position = Vector3(x, 0, z)
			add_child(building)
			_box(building, Vector3(15, h, 29), Vector3(0, h * 0.5, 0), facade, "Haussmann facade")
			_box(building, Vector3(15.5, 1.4, 29.5), Vector3(0, h + 0.5, 0), _mat(Color(0.22,0.23,0.25)), "Mansard roof")
					# Road-facing facade: windows and balconies face the avenue, not the end wall.
			for floor in range(1, int(h / 3.2)):
				for col in range(5):
					var wz := -11.2 + float(col) * 5.6
					var window_mat := _mat(Color(0.12,0.20,0.27),0.22,0.18)
					window_mat.emission_enabled = true
					window_mat.emission = Color(1.0,0.57,0.25)
					window_mat.emission_energy_multiplier = 0.0
					building_window_materials.append(window_mat)
					_box(building, Vector3(0.12,1.85,1.55), Vector3(-float(side)*7.58,float(floor)*3.0,wz), window_mat, "Street-facing window")
					_box(building, Vector3(0.62,0.12,1.92), Vector3(-float(side)*7.25,float(floor)*3.0-1.0,wz), _mat(Color(0.24,0.24,0.23),0.42,0.55), "Stone balcony")
					_box(building, Vector3(0.52,0.42,0.055), Vector3(-float(side)*6.98,float(floor)*3.0-0.72,wz), _mat(Color(0.18,0.19,0.18),0.35,0.65), "Balcony rail")
			# Ground-floor shopfronts add recognisable Paris street detail.
			for shop in range(3):
				var shop_z := -10.0 + float(shop) * 10.0
				var shop_glass := _mat(Color(0.08,0.16,0.20),0.18,0.25)
				shop_glass.emission_enabled = true
				shop_glass.emission = Color(1.0,0.48,0.18)
				shop_glass.emission_energy_multiplier = 0.0
				shopfront_materials.append(shop_glass)
				_box(building, Vector3(0.14,2.35,3.0), Vector3(-float(side)*7.58,1.35,shop_z), shop_glass, "Shopfront glass")
				_box(building, Vector3(0.55,0.18,3.4), Vector3(-float(side)*7.25,2.65,shop_z), _mat(Color(0.55,0.16,0.08)), "Shop awning")
			_box(building, Vector3(0.38,h,0.32), Vector3(-float(side)*7.35,h*0.5,14.45), _mat(Color(0.84,0.79,0.70)), "Facade corner trim")
			_box(building, Vector3(15.3, 0.32, 29.8), Vector3(0, 3.2, 0), _mat(Color(0.86,0.82,0.74)), "Stone cornice")
	# Street lamps and trees for visual depth.
	for z in range(-1400, 0, 34):
		for side in [-1, 1]:
			var x := float(side) * 10.0
			_cylinder(self, 0.10, 5.5, Vector3(x, 2.75, float(z)), _mat(Color(0.12,0.13,0.14),0.35,0.7))
			_box(self, Vector3(1.2,0.12,0.12), Vector3(x - float(side)*0.45,5.35,float(z)), _mat(Color(0.13,0.14,0.15),0.35,0.5))
			var trunk := _cylinder(self, 0.22, 2.5, Vector3(float(side)*12.0,1.25,float(z)), _mat(Color(0.28,0.18,0.12)))
			var crown := _cylinder(self, 1.35, 2.5, Vector3(float(side)*12.0,3.1,float(z)), _mat(Color(0.13,0.32,0.19)))
			crown.scale = Vector3(1.0,1.0,1.0)



func _build_road_markings() -> void:
	# Add clear multi-lane guidance and junction stop bars without heavy textures.
	var lane_white := _mat(Color(0.82, 0.83, 0.80), 0.92)
	var stop_white := _mat(Color(0.93, 0.92, 0.86), 0.88)
	# Dashed separators divide the avenue into readable driving lanes.
	for lane_x in [-3.0, 3.0]:
		for z in range(-1440, 40, 24):
			_box(self, Vector3(0.13, 0.028, 9.0), Vector3(lane_x, 0.012, float(z)), lane_white, "Dashed lane divider")
	# Forward arrows are repeated along the two central travel lanes.
	for arrow_z in range(-1350, 0, 90):
		for arrow_x in [-6.0, 6.0]:
			_box(self, Vector3(0.18, 0.03, 1.45), Vector3(arrow_x, 0.018, float(arrow_z)), lane_white, "Lane direction arrow stem")
			var left_head := _box(self, Vector3(0.17, 0.03, 0.78), Vector3(arrow_x - 0.24, 0.018, float(arrow_z) - 0.53), lane_white, "Lane arrow left head")
			left_head.rotation.y = -0.62
			var right_head := _box(self, Vector3(0.17, 0.03, 0.78), Vector3(arrow_x + 0.24, 0.018, float(arrow_z) - 0.53), lane_white, "Lane arrow right head")
			right_head.rotation.y = 0.62
	# Stop bars sit just before each signalized pedestrian crossing.
	for junction in range(1, 8):
		var stop_z := -float(junction) * 180.0 + 10.0
		_box(self, Vector3(16.2, 0.035, 0.48), Vector3(0.0, 0.02, stop_z), stop_white, "Traffic signal stop line")


func _build_road_surface_details() -> void:
	# Subtle, lightweight street-surface details: manhole covers and curbside drains.
	var manhole_outer := _mat(Color(0.16, 0.17, 0.17), 0.78, 0.48)
	var manhole_inner := _mat(Color(0.23, 0.24, 0.23), 0.82, 0.38)
	var drain_metal := _mat(Color(0.12, 0.13, 0.13), 0.72, 0.62)
	var curb_stone := _mat(Color(0.48, 0.47, 0.44), 0.9, 0.0)
	# Small repeating curb stones make the pavement edge less like one solid slab.
	for z in range(-1440, 60, 8):
		for side in [-1, 1]:
			_box(self, Vector3(0.22, 0.16, 7.7), Vector3(float(side) * 9.08, -0.015, float(z)), curb_stone, "Granite curb segment")
	# Manhole covers sit flush with the asphalt at regular but varied intervals.
	for i in range(12):
		var cover_z := -float(i) * 118.0 - 34.0
		var cover_x := -4.8 if i % 2 == 0 else 4.8
		_cylinder(self, 0.52, 0.045, Vector3(cover_x, 0.005, cover_z), manhole_outer)
		_cylinder(self, 0.43, 0.048, Vector3(cover_x, 0.029, cover_z), manhole_inner)
		for groove in range(6):
			var groove_bar := _box(self, Vector3(0.055, 0.012, 0.56), Vector3(cover_x - 0.25 + float(groove) * 0.10, 0.056, cover_z), drain_metal, "Manhole cover groove")
			groove_bar.rotation.y = 0.18
	# Narrow storm-water grates along both gutters.
	for z in range(-1400, 40, 36):
		for side in [-1, 1]:
			var grate_x := float(side) * 8.25
			_box(self, Vector3(0.48, 0.035, 1.55), Vector3(grate_x, 0.006, float(z)), drain_metal, "Roadside storm drain")
			for bar in range(5):
				_box(self, Vector3(0.40, 0.018, 0.055), Vector3(grate_x, 0.03, float(z) - 0.58 + float(bar) * 0.29), manhole_inner, "Storm drain slot")


func _build_paris_street_signs() -> void:
	# Blue French street-name plates at the signalized junctions.
	var sign_blue := _mat(Color(0.025, 0.16, 0.34), 0.48, 0.12)
	var sign_post := _mat(Color(0.12, 0.14, 0.16), 0.42, 0.72)
	var street_names := [
		"RUE DE RIVOLI",
		"AV. DES CHAMPS-ELYSEES",
		"BOULEVARD SAINT-GERMAIN",
		"RUE DE LA PAIX",
		"AVENUE MONTAIGNE",
		"QUAI DE SEINE",
		"AVENUE VICTOR HUGO"
	]
	for junction in range(1, 8):
		var sign_z := -float(junction) * 180.0 + 18.0
		var street_name: String = street_names[junction - 1]
		for side in [-1, 1]:
			var x := float(side) * 9.55
			_cylinder(self, 0.075, 3.7, Vector3(x, 1.85, sign_z), sign_post)
			_box(self, Vector3(0.18, 0.72, 3.25), Vector3(x, 4.45, sign_z), sign_blue, "Paris street-name plate")
			var lettering := Label3D.new()
			lettering.name = "French street name"
			lettering.text = street_name
			lettering.font_size = 32
			lettering.outline_size = 7
			lettering.modulate = Color(0.97, 0.98, 1.0)
			lettering.position = Vector3(x - float(side) * 0.105, 4.45, sign_z)
			lettering.rotation.y = float(side) * PI * 0.5
			lettering.pixel_size = 0.0045
			add_child(lettering)

func _build_pedestrian_signals() -> void:
	# Compact pedestrian crossing indicators on both pavements at every junction.
	pedestrian_red_material = _mat(Color(0.85, 0.025, 0.018), 0.3, 0.0)
	pedestrian_red_material.emission_enabled = true
	pedestrian_red_material.emission = Color(1.0, 0.015, 0.008)
	pedestrian_red_material.emission_energy_multiplier = 2.2
	pedestrian_green_material = _mat(Color(0.015, 0.72, 0.12), 0.3, 0.0)
	pedestrian_green_material.emission_enabled = true
	pedestrian_green_material.emission = Color(0.01, 1.0, 0.08)
	pedestrian_green_material.emission_energy_multiplier = 0.0
	var pole_material := _mat(Color(0.10, 0.12, 0.13), 0.38, 0.68)
	var housing_material := _mat(Color(0.035, 0.045, 0.05), 0.34, 0.28)
	for junction in range(1, 8):
		var crossing_z := -float(junction) * 180.0 + 5.0
		for side in [-1, 1]:
			var x := float(side) * 9.45
			_cylinder(self, 0.065, 2.65, Vector3(x, 1.32, crossing_z), pole_material)
			_box(self, Vector3(0.42, 0.82, 0.28), Vector3(x, 2.95, crossing_z), housing_material, "Pedestrian crossing signal")
			var red_lamp := MeshInstance3D.new()
			var red_mesh := SphereMesh.new()
			red_mesh.radius = 0.105
			red_mesh.height = 0.21
			red_lamp.mesh = red_mesh
			red_lamp.material_override = pedestrian_red_material
			red_lamp.position = Vector3(x, 3.12, crossing_z + 0.155)
			add_child(red_lamp)
			var green_lamp := MeshInstance3D.new()
			var green_mesh := SphereMesh.new()
			green_mesh.radius = 0.105
			green_mesh.height = 0.21
			green_lamp.mesh = green_mesh
			green_lamp.material_override = pedestrian_green_material
			green_lamp.position = Vector3(x, 2.78, crossing_z + 0.155)
			add_child(green_lamp)
			_box(self, Vector3(0.52, 0.08, 0.48), Vector3(x, 0.12, crossing_z), pole_material, "Pedestrian signal base")


func _build_street_details() -> void:
	# Paris-style street furniture and signalized junctions, built from lightweight meshes.
	var iron := _mat(Color(0.075,0.085,0.09),0.38,0.72)
	var stone := _mat(Color(0.58,0.55,0.49),0.82,0.0)
	var wood := _mat(Color(0.34,0.19,0.10),0.72,0.0)
	var glass := _mat(Color(0.22,0.36,0.40,0.38),0.16,0.22)
	signal_red_material = _mat(Color(0.9,0.035,0.02),0.28,0.0)
	signal_red_material.emission_enabled = true
	signal_red_material.emission = Color(1.0,0.025,0.01)
	signal_red_material.emission_energy_multiplier = 0.08
	signal_amber_material = _mat(Color(0.95,0.48,0.025),0.28,0.0)
	signal_amber_material.emission_enabled = true
	signal_amber_material.emission = Color(1.0,0.32,0.01)
	signal_amber_material.emission_energy_multiplier = 0.08
	signal_green_material = _mat(Color(0.025,0.72,0.16),0.28,0.0)
	signal_green_material.emission_enabled = true
	signal_green_material.emission = Color(0.01,1.0,0.12)
	signal_green_material.emission_energy_multiplier = 1.8

	# Distinctive Parisian black-green traffic signals at major crossings.
	for junction in range(1,8):
		var z := -float(junction) * 180.0
		for side in [-1,1]:
			var x := float(side) * 8.15
			_cylinder(self,0.075,4.4,Vector3(x,2.2,z),iron)
			_box(self,Vector3(0.42,1.12,0.34),Vector3(x,4.75,z),iron,"Traffic signal housing")
			_box(self,Vector3(0.20,0.20,0.055),Vector3(x,5.08,z+0.19),signal_red_material,"Red traffic signal")
			_box(self,Vector3(0.20,0.20,0.055),Vector3(x,4.76,z+0.19),signal_amber_material,"Amber traffic signal")
			_box(self,Vector3(0.20,0.20,0.055),Vector3(x,4.44,z+0.19),signal_green_material,"Green traffic signal")
			_box(self,Vector3(0.55,0.07,0.42),Vector3(x,0.12,z),stone,"Signal pole base")

	# Stone bollards, benches and compact glass bus shelters along the pavements.
	for i in range(1,25):
		var z := -float(i) * 52.0
		for side in [-1,1]:
			var x := float(side) * 9.65
			_cylinder(self,0.13,0.95,Vector3(x,0.48,z),iron)
			_cylinder(self,0.17,0.12,Vector3(x,0.96,z),stone)
		if i % 3 == 0:
			for side in [-1,1]:
				var bx := float(side) * 11.1
				_box(self,Vector3(1.9,0.13,0.48),Vector3(bx,0.62,z-8.0),wood,"Paris pavement bench")
				for leg_x in [-0.72,0.72]:
					_box(self,Vector3(0.10,0.58,0.12),Vector3(bx+leg_x,0.31,z-8.0),iron,"Bench leg")
				_box(self,Vector3(1.9,0.48,0.12),Vector3(bx,0.91,z-8.22),wood,"Bench backrest")

	for shelter_index in range(3):
		var sz := -float(shelter_index+1) * 360.0 - 55.0
		var sx := 11.4 if shelter_index % 2 == 0 else -11.4
		_box(self,Vector3(3.2,0.12,5.4),Vector3(sx,2.65,sz),iron,"Bus shelter roof")
		for post_x in [-1.48,1.48]:
			for post_z in [-2.5,2.5]:
				_box(self,Vector3(0.09,2.55,0.09),Vector3(sx+post_x,1.32,sz+post_z),iron,"Bus shelter frame")
		_box(self,Vector3(0.06,2.2,4.8),Vector3(sx-1.48,1.35,sz),glass,"Bus shelter glass")
		_box(self,Vector3(2.2,0.12,0.48),Vector3(sx,0.72,sz+1.75),wood,"Bus stop bench")
		_box(self,Vector3(0.72,1.1,0.10),Vector3(sx+1.15,1.2,sz-2.8),_mat(Color(0.10,0.27,0.32),0.32,0.15),"Bus stop information panel")

func _build_pedestrians() -> void:
	# One lightweight pedestrian at each crossing; simple geometry keeps mobile cost low.
	var skin := _mat(Color(0.72, 0.48, 0.34), 0.86, 0.0)
	var clothes := [
		_mat(Color(0.12, 0.22, 0.42)),
		_mat(Color(0.52, 0.12, 0.10)),
		_mat(Color(0.12, 0.34, 0.24)),
		_mat(Color(0.42, 0.34, 0.16)),
		_mat(Color(0.20, 0.20, 0.24)),
		_mat(Color(0.12, 0.32, 0.42)),
		_mat(Color(0.42, 0.18, 0.32))
	]
	var dark_clothes := _mat(Color(0.055, 0.065, 0.075), 0.9, 0.0)
	for junction in range(1, 8):
		var crossing_z := -float(junction) * 180.0 + 5.0
		var actor := Node3D.new()
		actor.name = "Paris pedestrian %02d" % junction
		actor.position = Vector3(-8.0, 0.0, crossing_z)
		add_child(actor)
		var outfit: Material = clothes[(junction - 1) % clothes.size()]
		var torso := MeshInstance3D.new()
		var torso_mesh := CapsuleMesh.new()
		torso_mesh.radius = 0.23
		torso_mesh.height = 0.78
		torso.mesh = torso_mesh
		torso.material_override = outfit
		torso.position.y = 1.02
		torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		actor.add_child(torso)
		var head := MeshInstance3D.new()
		var head_mesh := SphereMesh.new()
		head_mesh.radius = 0.17
		head_mesh.height = 0.34
		head.mesh = head_mesh
		head.material_override = skin
		head.position.y = 1.57
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		actor.add_child(head)
		var left_leg := Node3D.new()
		left_leg.position = Vector3(-0.12, 0.68, 0.0)
		actor.add_child(left_leg)
		var right_leg := Node3D.new()
		right_leg.position = Vector3(0.12, 0.68, 0.0)
		actor.add_child(right_leg)
		for leg in [left_leg, right_leg]:
			var leg_mesh := MeshInstance3D.new()
			var capsule := CapsuleMesh.new()
			capsule.radius = 0.085
			capsule.height = 0.68
			leg_mesh.mesh = capsule
			leg_mesh.material_override = dark_clothes
			leg_mesh.position.y = -0.32
			leg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			leg.add_child(leg_mesh)
		var left_arm := Node3D.new()
		left_arm.position = Vector3(-0.28, 1.28, 0.0)
		actor.add_child(left_arm)
		var right_arm := Node3D.new()
		right_arm.position = Vector3(0.28, 1.28, 0.0)
		actor.add_child(right_arm)
		for arm in [left_arm, right_arm]:
			var arm_mesh := MeshInstance3D.new()
			var arm_capsule := CapsuleMesh.new()
			arm_capsule.radius = 0.07
			arm_capsule.height = 0.58
			arm_mesh.mesh = arm_capsule
			arm_mesh.material_override = outfit
			arm_mesh.position.y = -0.25
			arm_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arm.add_child(arm_mesh)
		pedestrians.append({
			"actor": actor,
			"left_leg": left_leg,
			"right_leg": right_leg,
			"left_arm": left_arm,
			"right_arm": right_arm,
			"progress": 0.0,
			"has_crossed": false,
			"phase": float(junction) * 0.7
		})


func _update_pedestrians(delta: float) -> void:
	# Once a pedestrian steps onto the crossing, let them finish safely even
	# if the traffic phase changes. Each pedestrian crosses only once per green.
	for pedestrian in pedestrians:
		var actor: Node3D = pedestrian["actor"]
		if not is_instance_valid(actor):
			continue
		var progress: float = float(pedestrian["progress"])
		var has_crossed: bool = bool(pedestrian["has_crossed"])
		if not pedestrian_walk_active:
			pedestrian["has_crossed"] = false
		elif has_crossed and progress >= 1.0:
			progress = 0.0
			has_crossed = false
		var should_walk := (pedestrian_walk_active and not has_crossed) or (progress > 0.0 and progress < 1.0)
		if should_walk:
			progress = minf(1.0, progress + delta / 6.5)
			pedestrian["progress"] = progress
			if progress >= 1.0:
				pedestrian["has_crossed"] = true
			actor.position.x = lerpf(-8.0, 8.0, progress)
			actor.rotation.y = 0.0
			var phase: float = float(pedestrian["phase"]) + progress * 22.0
			var swing := sin(phase) * 0.48 if progress < 1.0 else 0.0
			(pedestrian["left_leg"] as Node3D).rotation.z = swing
			(pedestrian["right_leg"] as Node3D).rotation.z = -swing
			(pedestrian["left_arm"] as Node3D).rotation.z = -swing * 0.72
			(pedestrian["right_arm"] as Node3D).rotation.z = swing * 0.72
		else:
			pedestrian["progress"] = 0.0
			actor.position.x = -8.0
			(pedestrian["left_leg"] as Node3D).rotation.z = 0.0
			(pedestrian["right_leg"] as Node3D).rotation.z = 0.0
			(pedestrian["left_arm"] as Node3D).rotation.z = 0.0
			(pedestrian["right_arm"] as Node3D).rotation.z = 0.0

func _update_traffic_signals(delta: float) -> void:
	# A repeating 18-second cycle. Inactive lamps become visibly dark, not just dim.
	signal_clock = fposmod(signal_clock + delta, 18.0)
	var green_active := signal_clock < 9.0
	var amber_active := signal_clock >= 9.0 and signal_clock < 11.0
	var red_active := signal_clock >= 11.0
	if is_instance_valid(signal_red_material):
		signal_red_material.albedo_color = Color(0.9, 0.035, 0.02) if red_active else Color(0.035, 0.008, 0.006)
		signal_red_material.emission_energy_multiplier = 2.4 if red_active else 0.0
	if is_instance_valid(signal_amber_material):
		signal_amber_material.albedo_color = Color(0.95, 0.48, 0.025) if amber_active else Color(0.035, 0.018, 0.004)
		signal_amber_material.emission_energy_multiplier = 2.2 if amber_active else 0.0
	if is_instance_valid(signal_green_material):
		signal_green_material.albedo_color = Color(0.025, 0.72, 0.16) if green_active else Color(0.004, 0.025, 0.008)
		signal_green_material.emission_energy_multiplier = 2.4 if green_active else 0.0
	# Pedestrians may cross only while vehicle traffic has a red light.
	var pedestrian_can_walk := red_active
	pedestrian_walk_active = pedestrian_can_walk
	if is_instance_valid(pedestrian_red_material):
		pedestrian_red_material.albedo_color = Color(0.85, 0.025, 0.018) if not pedestrian_can_walk else Color(0.035, 0.006, 0.004)
		pedestrian_red_material.emission_energy_multiplier = 2.2 if not pedestrian_can_walk else 0.0
	if is_instance_valid(pedestrian_green_material):
		pedestrian_green_material.albedo_color = Color(0.015, 0.72, 0.12) if pedestrian_can_walk else Color(0.004, 0.025, 0.008)
		pedestrian_green_material.emission_energy_multiplier = 2.4 if pedestrian_can_walk else 0.0

func _build_night_lighting() -> void:
	# Sparse, low-cost warm street lighting: fixtures switch on smoothly after sunset.
	var lamp_metal := _mat(Color(0.10,0.11,0.12),0.34,0.62)
	var lamp_glass := StandardMaterial3D.new()
	lamp_glass.albedo_color = Color(1.0,0.72,0.36)
	lamp_glass.emission_enabled = true
	lamp_glass.emission = Color(1.0,0.58,0.24)
	lamp_glass.emission_energy_multiplier = 0.0
	for z in range(-1360, 0, 102):
		for side in [-1,1]:
			var x := float(side) * 9.8
			var fixture := Node3D.new()
			fixture.position = Vector3(x,5.25,float(z))
			add_child(fixture)
			_box(fixture,Vector3(0.12,0.12,0.72),Vector3(-float(side)*0.38,0.0,0.0),lamp_metal,"Street lamp arm")
			var bulb := _box(fixture,Vector3(0.34,0.10,0.48),Vector3(-float(side)*0.72,-0.08,0.0),lamp_glass,"Warm street lamp")
			var glow := OmniLight3D.new()
			glow.name = "Paris street light"
			glow.position = Vector3(-float(side)*0.72,-0.18,0.0)
			glow.light_color = Color(1.0,0.68,0.38)
			glow.light_energy = 0.0
			glow.omni_range = 12.0
			glow.shadow_enabled = false
			fixture.add_child(glow)
			street_lamp_lights.append(glow)
	_update_day_night(0.0)

func _build_landmarks() -> void:
	var bronze := _mat(Color(0.40,0.29,0.18),0.55,0.65)
	# Eiffel Tower, visible ahead in the skyline.
	var tower := Node3D.new()
	tower.position = Vector3(-35,0,-210)
	add_child(tower)
	_box(tower, Vector3(13,1.2,13), Vector3(0,0.6,0), bronze)
	_box(tower, Vector3(8,1.0,8), Vector3(0,7,0), bronze)
	for y in range(1, 13):
		var yy := float(y) * 2.0
		var w := 13.0 - float(y) * 0.82
		var bar := _box(tower, Vector3(w,0.42,0.5), Vector3(0,yy,0), bronze)
		bar.rotation.z = 0.0
		for side in [-1,1]:
			var leg := _box(tower, Vector3(0.55,2.3,0.55), Vector3(float(side)*(7.0-float(y)*0.5),yy,0), bronze)
			leg.rotation.z = float(side) * -0.22
	_box(tower, Vector3(0.7,12,0.7), Vector3(0,28,0), bronze)
	# Arc de Triomphe as a recognizable monumental arch.
	var arc := Node3D.new()
	arc.position = Vector3(42,0,-390)
	add_child(arc)
	var stone := _mat(Color(0.68,0.61,0.50))
	_box(arc, Vector3(18,3,10), Vector3(0,19,0), stone)
	_box(arc, Vector3(4,18,10), Vector3(-7,9,0), stone)
	_box(arc, Vector3(4,18,10), Vector3(7,9,0), stone)
	# Seine river and embankments running parallel to a distant avenue.
	var water := _mat(Color(0.10,0.30,0.39),0.22,0.35)
	_box(self, Vector3(42,0.3,360), Vector3(65,-0.08,-600), water, "River Seine")
	for side in [-1,1]:
		_box(self, Vector3(1.0,1.1,360), Vector3(43 + float(side)*21.5,0.45,-600), stone, "Seine embankment")

func _make_supercar_surface(profile: Array[Vector4], radial_segments: int = 24) -> ArrayMesh:
	# Each profile point is (longitudinal Z, half-width, center-height, half-height).
	# Interpolated elliptical rings create a continuous curved surface instead of stacked boxes.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in range(profile.size() - 1):
		var p0: Vector4 = profile[ring]
		var p1: Vector4 = profile[ring + 1]
		for segment in range(radial_segments):
			var angle0 := TAU * float(segment) / float(radial_segments)
			var angle1 := TAU * float(segment + 1) / float(radial_segments)
			var v00 := Vector3(cos(angle0) * p0.y, p0.z + sin(angle0) * p0.w, p0.x)
			var v01 := Vector3(cos(angle1) * p0.y, p0.z + sin(angle1) * p0.w, p0.x)
			var v10 := Vector3(cos(angle0) * p1.y, p1.z + sin(angle0) * p1.w, p1.x)
			var v11 := Vector3(cos(angle1) * p1.y, p1.z + sin(angle1) * p1.w, p1.x)
			tool.add_vertex(v00)
			tool.add_vertex(v01)
			tool.add_vertex(v10)
			tool.add_vertex(v01)
			tool.add_vertex(v11)
			tool.add_vertex(v10)
	tool.generate_normals()
	return tool.commit()

func _make_led_ribbon(points: Array[Vector2], widths: Array[float], z_depth: float) -> ArrayMesh:
	# Smooth, tapered light blade drawn as a thin curved strip on the body surface.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var direction := (points[i + 1] - points[i]).normalized()
		var normal := Vector2(-direction.y, direction.x)
		var left0 := points[i] + normal * widths[i] * 0.5
		var right0 := points[i] - normal * widths[i] * 0.5
		var left1 := points[i + 1] + normal * widths[i + 1] * 0.5
		var right1 := points[i + 1] - normal * widths[i + 1] * 0.5
		var a := Vector3(left0.x, left0.y, z_depth)
		var b := Vector3(right0.x, right0.y, z_depth)
		var c := Vector3(left1.x, left1.y, z_depth)
		var d := Vector3(right1.x, right1.y, z_depth)
		tool.add_vertex(a)
		tool.add_vertex(b)
		tool.add_vertex(c)
		tool.add_vertex(b)
		tool.add_vertex(d)
		tool.add_vertex(c)
	tool.generate_normals()
	return tool.commit()

func _make_side_ribbon(points: Array[Vector2], widths: Array[float], x_depth: float) -> ArrayMesh:
	# Curved tapered panel on the car flank. Vector2 stores (height, length).
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var direction := (points[i + 1] - points[i]).normalized()
		var normal := Vector2(-direction.y, direction.x)
		var left0 := points[i] + normal * widths[i] * 0.5
		var right0 := points[i] - normal * widths[i] * 0.5
		var left1 := points[i + 1] + normal * widths[i + 1] * 0.5
		var right1 := points[i + 1] - normal * widths[i + 1] * 0.5
		tool.add_vertex(Vector3(x_depth, left0.x, left0.y))
		tool.add_vertex(Vector3(x_depth, right0.x, right0.y))
		tool.add_vertex(Vector3(x_depth, left1.x, left1.y))
		tool.add_vertex(Vector3(x_depth, right0.x, right0.y))
		tool.add_vertex(Vector3(x_depth, right1.x, right1.y))
		tool.add_vertex(Vector3(x_depth, left1.x, left1.y))
	tool.generate_normals()
	return tool.commit()

func _add_side_blade(parent: Node3D, points: Array[Vector2], widths: Array[float], x_depth: float, material: Material, node_name: String) -> void:
	var blade := MeshInstance3D.new()
	blade.name = node_name
	blade.mesh = _make_side_ribbon(points, widths, x_depth)
	blade.material_override = material
	blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(blade)

func _add_led_blade(parent: Node3D, points: Array[Vector2], widths: Array[float], z_depth: float, material: Material, node_name: String) -> void:
	var blade := MeshInstance3D.new()
	blade.name = node_name
	blade.mesh = _make_led_ribbon(points, widths, z_depth)
	blade.material_override = material
	blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(blade)

func _build_car() -> void:
	car = Node3D.new()
	car.position = Vector3.ZERO
	add_child(car)
	# Low, wide wedge-shaped supercar silhouette inspired by modern Italian exotics.
	# Keep the wheel pivots and light mounting coordinates stable for animation.
	var yellow := _mat(Color(1.0,0.70,0.008),0.20,0.78)
	var yellow_dark := _mat(Color(0.82,0.52,0.012),0.22,0.72)
	var black := _mat(Color(0.018,0.024,0.030),0.22,0.42)
	var carbon := _mat(Color(0.028,0.035,0.042),0.34,0.62)
	var glass := _mat(Color(0.018,0.055,0.078),0.10,0.58)
	var trim := _mat(Color(0.38,0.41,0.44),0.22,0.86)
	var led := _mat(Color(0.78,0.90,1.0),0.16,0.18)
	# Purpose-built low, wide supercar body: tapered nose, broad wheel shoulders,
	# pinched waist and muscular rear haunches. Front is negative Z.
	var body_profile: Array[Vector4] = [
		Vector4(-2.52,0.08,0.53,0.07),
		Vector4(-2.38,0.48,0.55,0.13),
		Vector4(-2.12,0.78,0.57,0.19),
		Vector4(-1.72,0.94,0.59,0.23),
		Vector4(-1.28,1.02,0.61,0.26),
		Vector4(-0.72,1.04,0.63,0.29),
		Vector4(0.05,1.02,0.64,0.30),
		Vector4(0.82,1.06,0.63,0.30),
		Vector4(1.42,1.09,0.61,0.28),
		Vector4(1.88,1.02,0.58,0.23),
		Vector4(2.20,0.88,0.55,0.18),
		Vector4(2.42,0.52,0.53,0.12),
		Vector4(2.49,0.10,0.52,0.06)
	]
	var body_shell := MeshInstance3D.new()
	body_shell.name = "Sculpted one-piece wedge supercar body"
	body_shell.mesh = _make_supercar_surface(body_profile, 32)
	body_shell.material_override = yellow
	car.add_child(body_shell)
	# Low fighter-jet canopy with a sloping windscreen and tapered rear glass.
	var canopy_profile: Array[Vector4] = [
		Vector4(-1.12,0.48,0.94,0.08),
		Vector4(-0.92,0.64,1.00,0.20),
		Vector4(-0.58,0.70,1.04,0.29),
		Vector4(-0.12,0.72,1.06,0.32),
		Vector4(0.42,0.72,1.05,0.31),
		Vector4(0.82,0.68,1.00,0.26),
		Vector4(1.10,0.48,0.91,0.12)
	]
	var canopy := MeshInstance3D.new()
	canopy.name = "Panoramic fighter jet glass canopy"
	canopy.mesh = _make_supercar_surface(canopy_profile, 32)
	canopy.material_override = glass
	car.add_child(canopy)
	# Side glazing, deep air channels and angular door sculpting.
	for side in [-1,1]:
		var side_sign := float(side)
		_box(car,Vector3(0.055,0.30,0.82),Vector3(side_sign*0.805,1.12,-0.02),glass,"Dark side window")
		var window_divider := _box(car,Vector3(0.075,0.34,0.10),Vector3(side_sign*0.84,1.10,0.37),black,"Side window divider")
		window_divider.rotation.x = -0.10
		var mirror_stem := _box(car,Vector3(0.08,0.12,0.24),Vector3(side_sign*0.88,1.05,-0.63),carbon,"Mirror stem")
		mirror_stem.rotation.y = side_sign*0.20
		var mirror := MeshInstance3D.new()
		mirror.name = "Sculpted aerodynamic teardrop mirror"
		var mirror_mesh := SphereMesh.new()
		mirror_mesh.radius = 0.17
		mirror_mesh.height = 0.22
		mirror.mesh = mirror_mesh
		mirror.scale = Vector3(1.0,0.72,1.35)
		mirror.position = Vector3(side_sign*1.02,1.10,-0.70)
		mirror.rotation.y = side_sign*0.20
		mirror.material_override = yellow
		car.add_child(mirror)
		_box(car,Vector3(0.13,0.19,2.55),Vector3(side_sign*1.04,0.43,0.04),carbon,"Deep carbon side skirt")
		_add_side_blade(car,[
			Vector2(0.61,-0.38),
			Vector2(0.66,0.12),
			Vector2(0.72,0.62),
			Vector2(0.79,1.05)
		],[0.018,0.026,0.022,0.010],side_sign*1.052,yellow_dark,"Flowing sculpted door crease")
		# Deep, tapered rear-quarter intake with a raised painted edge instead of a box.
		_add_side_blade(car,[
			Vector2(0.69,0.78),
			Vector2(0.76,1.02),
			Vector2(0.87,1.38),
			Vector2(0.83,1.58)
		],[0.025,0.15,0.20,0.045],side_sign*1.058,black,"Recessed tapered rear side intake")
		_add_side_blade(car,[
			Vector2(0.78,1.00),
			Vector2(0.86,1.30),
			Vector2(0.84,1.48)
		],[0.012,0.018,0.008],side_sign*1.064,yellow_dark,"Sculpted intake upper rim")
		_add_side_blade(car,[
			Vector2(0.55,-0.82),
			Vector2(0.52,-0.15),
			Vector2(0.55,0.48)
		],[0.018,0.028,0.012],side_sign*1.076,carbon,"Layered aerodynamic side blade")
	# Continuous curved fender lips, built as a single triangle strip per wheel.
	for side in [-1, 1]:
		for wheel_z in [-1.45, 1.45]:
			var arch_surface := SurfaceTool.new()
			arch_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			for arch_step in range(16):
				var a0: float = PI * float(arch_step) / 16.0
				var a1: float = PI * float(arch_step + 1) / 16.0
				var outer0 := Vector3(float(side) * 1.035, 0.64 + sin(a0) * 0.52, float(wheel_z) + cos(a0) * 0.52)
				var inner0 := Vector3(float(side) * 1.035, 0.64 + sin(a0) * 0.43, float(wheel_z) + cos(a0) * 0.43)
				var outer1 := Vector3(float(side) * 1.035, 0.64 + sin(a1) * 0.52, float(wheel_z) + cos(a1) * 0.52)
				var inner1 := Vector3(float(side) * 1.035, 0.64 + sin(a1) * 0.43, float(wheel_z) + cos(a1) * 0.43)
				arch_surface.add_vertex(outer0)
				arch_surface.add_vertex(inner0)
				arch_surface.add_vertex(outer1)
				arch_surface.add_vertex(inner0)
				arch_surface.add_vertex(inner1)
				arch_surface.add_vertex(outer1)
			arch_surface.generate_normals()
			var arch_instance := MeshInstance3D.new()
			arch_instance.name = "Continuous curved wheel fender"
			arch_instance.mesh = arch_surface.commit()
			var arch_material := StandardMaterial3D.new()
			arch_material.albedo_color = Color(1.0, 0.70, 0.008)
			arch_material.metallic = 0.20
			arch_material.roughness = 0.32
			arch_material.cull_mode = BaseMaterial3D.CULL_DISABLED
			arch_instance.material_override = arch_material
			car.add_child(arch_instance)
	# Wheel pivots are deliberately kept at the proven ride height.
	var tire := _mat(Color(0.012,0.015,0.019),0.82,0.02)
	var rim := _mat(Color(0.58,0.61,0.65),0.18,0.92)
	for x in [-1.08,1.08]:
		for z in [-1.45,1.45]:
			var wheel_pivot := Node3D.new()
			wheel_pivot.name = "Front wheel steering pivot" if z < 0.0 else "Rear wheel pivot"
			wheel_pivot.position = Vector3(x,0.64,z)
			car.add_child(wheel_pivot)
			# One shared spin group keeps the tire, brake disc and alloy spokes rotating together.
			var wheel_spin := Node3D.new()
			wheel_spin.name = "Rotating wheel assembly"
			wheel_spin.rotation.z = PI/2
			wheel_pivot.add_child(wheel_spin)
			var wheel := _cylinder(wheel_spin,0.43,0.28,Vector3.ZERO,tire)
			var brake_disc_mat := _mat(Color(0.30,0.32,0.34),0.38,0.82)
			var brake_disc := _cylinder(wheel_spin,0.315,0.035,Vector3(signf(x)*0.125,0.0,0.0),brake_disc_mat)
			var hub := _cylinder(wheel_spin,0.205,0.30,Vector3(signf(x)*0.145,0.0,0.0),rim)
			var rim_lip_mesh := TorusMesh.new()
			rim_lip_mesh.inner_radius = 0.335
			rim_lip_mesh.outer_radius = 0.365
			rim_lip_mesh.rings = 32
			rim_lip_mesh.ring_segments = 12
			var rim_lip := MeshInstance3D.new()
			rim_lip.name = "Polished alloy outer rim lip"
			rim_lip.mesh = rim_lip_mesh
			rim_lip.material_override = trim
			rim_lip.rotation.z = PI * 0.5
			rim_lip.position.x = signf(x) * 0.155
			wheel_spin.add_child(rim_lip)
			# Five slim rounded alloy spokes replace the chunky rectangular bars.
			for spoke_index in range(5):
				var spoke_angle := float(spoke_index) * TAU / 5.0
				var spoke_position := Vector3(signf(x)*0.166,sin(spoke_angle)*0.145,cos(spoke_angle)*0.145)
				var spoke := MeshInstance3D.new()
				spoke.name = "Rounded forged alloy spoke"
				var spoke_mesh := CapsuleMesh.new()
				spoke_mesh.radius = 0.032
				spoke_mesh.height = 0.30
				spoke.mesh = spoke_mesh
				spoke.position = spoke_position
				spoke.rotation.x = spoke_angle
				spoke.material_override = trim
				wheel_spin.add_child(spoke)
			# A fixed red performance caliper sits over the disc, outside the rotating group.
			var caliper_mat := _mat(Color(0.16,0.18,0.20),0.30,0.62)
			_box(wheel_pivot,Vector3(0.055,0.15,0.10),Vector3(signf(x)*0.165,0.13,0.16),caliper_mat,"Compact dark brake caliper")
			player_wheel_nodes.append(wheel_spin)
			if z < 0.0:
				player_front_wheel_nodes.append(wheel_pivot)
	# Thin, sculpted Y-signature lamps: curved blades instead of square light blocks.
	for side in [-1,1]:
		var sign_side := float(side)
		var head_points: Array[Vector2] = [
			Vector2(sign_side*0.92,0.82),
			Vector2(sign_side*0.78,0.79),
			Vector2(sign_side*0.62,0.75),
			Vector2(sign_side*0.48,0.70)
		]
		_add_led_blade(car,head_points,[0.018,0.032,0.030,0.012],-2.31,black,"Inset angular headlamp housing")
		_add_led_blade(car,head_points,[0.010,0.022,0.020,0.006],-2.345,led,"Curved Y signature LED")
		var branch_points: Array[Vector2] = [
			Vector2(sign_side*0.78,0.79),
			Vector2(sign_side*0.87,0.73),
			Vector2(sign_side*0.94,0.66)
		]
		_add_led_blade(car,branch_points,[0.022,0.018,0.006],-2.346,led,"Split Y headlamp branch")
		var rear_points: Array[Vector2] = [
			Vector2(sign_side*0.96,0.72),
			Vector2(sign_side*0.80,0.76),
			Vector2(sign_side*0.63,0.74),
			Vector2(sign_side*0.48,0.68)
		]
		var tail_red := _mat(Color(0.72,0.012,0.008),0.18,0.12)
		_add_led_blade(car,rear_points,[0.018,0.034,0.030,0.010],2.315,tail_red,"Sculpted rear Y LED blade")
		# Recessed rear exhaust openings are separated from the illuminated lamp.
		_box(car,Vector3(0.42,0.10,0.08),Vector3(sign_side*0.70,0.49,2.29),black,"Rear exhaust recess")
	# Low trapezoid-like front intake and a sharp carbon splitter.
	_box(car,Vector3(0.78,0.12,0.055),Vector3(0,0.63,-2.30),black,"Wide recessed front intake")
	_box(car,Vector3(1.62,0.055,0.30),Vector3(0,0.43,-2.35),carbon,"Full-width carbon front splitter")
	# Rear engine cooling slots and a light, raised aero blade.
	for side in [-1,1]:
		for vent_index in range(3):
			var vent := _box(car,Vector3(0.30,0.025,0.045),Vector3(float(side)*0.48,0.89,1.88+float(vent_index)*0.10),black,"Rear engine cooling slot")
			vent.rotation.x = -0.10
		var wing_support := _box(car,Vector3(0.045,0.15,0.06),Vector3(float(side)*0.72,0.96,1.92),carbon,"Slim rear wing support")
		wing_support.rotation.x = -0.10
	_box(car,Vector3(1.82,0.055,0.18),Vector3(0,1.055,1.98),carbon,"Slim aerodynamic rear wing")
	# Long hood creases and crisp lower side blades.
	for side in [-1,1]:
		var hood_crease := _box(car,Vector3(0.025,0.018,1.18),Vector3(float(side)*0.66,0.805,-1.48),yellow_dark,"Fine sculpted hood crease")
		hood_crease.rotation.x = -0.035
		var side_blade := _box(car,Vector3(0.035,0.055,1.55),Vector3(float(side)*1.075,0.52,-0.05),yellow_dark,"Slim lower aerodynamic side blade")
		side_blade.rotation.x = -0.025
		# Three narrow cooling slats add depth to the rear quarter intake.
		for vent_index in range(3):
			var side_vent := _box(car,Vector3(0.035,0.035,0.34),Vector3(float(side)*1.075,0.78,0.98+float(vent_index)*0.10),carbon,"Rear quarter cooling slat")
			side_vent.rotation.x = -0.08

func _build_vehicle_lights() -> void:
	# Low-cost vehicle lighting: forward beams and responsive rear brake lamps.
	for side in [-1, 1]:
		var headlamp := SpotLight3D.new()
		headlamp.name = "Front headlamp"
		headlamp.position = Vector3(float(side) * 0.68, 0.68, -2.12)
		headlamp.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
		headlamp.light_color = Color(0.86, 0.92, 1.0)
		headlamp.light_energy = 0.08
		headlamp.spot_range = 34.0
		headlamp.spot_angle = 27.0
		headlamp.shadow_enabled = false
		car.add_child(headlamp)
		forward_headlights.append(headlamp)

		var lens := MeshInstance3D.new()
		var lens_mesh := BoxMesh.new()
		lens_mesh.size = Vector3(0.50, 0.19, 0.075)
		lens.mesh = lens_mesh
		var lens_material := StandardMaterial3D.new()
		lens_material.albedo_color = Color(0.82, 0.012, 0.008)
		lens_material.emission_enabled = true
		lens_material.emission = Color(1.0, 0.012, 0.006)
		lens_material.emission_energy_multiplier = 0.8
		lens.material_override = lens_material
		lens.position = Vector3(float(side) * 0.72, 0.72, 2.25)
		car.add_child(lens)
		rear_lens_materials.append(lens_material)

		# Red rear lamps brighten during braking.
		var rear_light := OmniLight3D.new()
		rear_light.name = "Rear brake and tail lamp"
		rear_light.position = Vector3(float(side) * 0.72, 0.72, 2.34)
		rear_light.light_color = Color(1.0, 0.018, 0.008)
		rear_light.light_energy = 0.75
		rear_light.omni_range = 5.0
		rear_light.shadow_enabled = false
		car.add_child(rear_light)
		rear_lights.append(rear_light)

		# Separate white lamps illuminate when reversing.
		var reverse_lens := MeshInstance3D.new()
		var reverse_mesh := BoxMesh.new()
		reverse_mesh.size = Vector3(0.19, 0.09, 0.045)
		reverse_lens.mesh = reverse_mesh
		var reverse_material := StandardMaterial3D.new()
		reverse_material.albedo_color = Color(0.82, 0.9, 1.0)
		reverse_material.emission_enabled = true
		reverse_material.emission = Color(0.72, 0.88, 1.0)
		reverse_material.emission_energy_multiplier = 0.0
		reverse_lens.material_override = reverse_material
		reverse_lens.position = Vector3(float(side) * 0.72, 0.57, 2.27)
		car.add_child(reverse_lens)

		var reverse_light := OmniLight3D.new()
		reverse_light.name = "White reverse lamp"
		reverse_light.position = Vector3(float(side) * 0.72, 0.58, 2.38)
		reverse_light.light_color = Color(0.72, 0.86, 1.0)
		reverse_light.light_energy = 0.0
		reverse_light.omni_range = 4.0
		reverse_light.shadow_enabled = false
		car.add_child(reverse_light)
		reverse_lights.append(reverse_light)

		# Amber front and rear indicators, triggered by steering input.
		var indicator_material := StandardMaterial3D.new()
		indicator_material.albedo_color = Color(0.22, 0.075, 0.008)
		indicator_material.emission_enabled = true
		indicator_material.emission = Color(1.0, 0.28, 0.015)
		indicator_material.emission_energy_multiplier = 0.0
		indicator_materials.append(indicator_material)
		for lamp_z in [-2.30, 2.30]:
			var indicator_lens := MeshInstance3D.new()
			var indicator_mesh := BoxMesh.new()
			indicator_mesh.size = Vector3(0.16, 0.12, 0.06)
			indicator_lens.mesh = indicator_mesh
			indicator_lens.material_override = indicator_material
			indicator_lens.position = Vector3(float(side) * 0.96, 0.72, lamp_z)
			car.add_child(indicator_lens)
		var indicator_light := OmniLight3D.new()
		indicator_light.name = "Amber turn indicator"
		indicator_light.position = Vector3(float(side) * 0.96, 0.72, -2.34)
		indicator_light.light_color = Color(1.0, 0.28, 0.015)
		indicator_light.light_energy = 0.0
		indicator_light.omni_range = 2.5
		indicator_light.shadow_enabled = false
		car.add_child(indicator_light)
		indicator_lights.append(indicator_light)

func _update_vehicle_indicators(delta: float) -> void:
	# Flash the matching side while the player steers; release steering to cancel.
	indicator_clock = fposmod(indicator_clock + delta, 0.8)
	var flash_on := indicator_clock < 0.4
	for i in range(indicator_materials.size()):
		var selected := (i == 0 and steering < -0.25) or (i == 1 and steering > 0.25)
		indicator_materials[i].emission_energy_multiplier = 2.0 if selected and flash_on else 0.0
		indicator_materials[i].albedo_color = Color(1.0, 0.32, 0.025) if selected and flash_on else Color(0.22, 0.075, 0.008)
		indicator_lights[i].light_energy = 0.8 if selected and flash_on else 0.0

func _build_traffic() -> void:
	var colors := [Color(0.78,0.08,0.045), Color(0.12,0.22,0.32), Color(0.82,0.82,0.78), Color(0.12,0.13,0.14), Color(0.72,0.55,0.16)]
	for i in range(5):
		var npc := Node3D.new()
		npc.position = Vector3(-4.7 if i % 2 == 0 else 4.7, 0.0, -42.0 - float(i) * 52.0)
		add_child(npc)
		var paint := _mat(colors[i],0.32,0.45)
		var dark := _mat(Color(0.035,0.045,0.055),0.24,0.25)
		var glass := _mat(Color(0.07,0.13,0.17),0.18,0.35)
		_box(npc,Vector3(1.85,0.62,4.0),Vector3(0,0.72,0),paint,"Traffic car body")
		_box(npc,Vector3(1.55,0.62,1.85),Vector3(0,1.30,0.12),glass,"Traffic car cabin")
		for wx in [-0.96,0.96]:
			for wz in [-1.25,1.25]:
				var wheel := _cylinder(npc,0.36,0.22,Vector3(wx,0.38,wz),dark)
				wheel.rotation.z = PI/2
		for lx in [-0.62,0.62]:
			_box(npc,Vector3(0.34,0.14,0.06),Vector3(lx,0.72,-2.03),_mat(Color(0.92,0.94,1.0),0.2),"Traffic headlight")
		var traffic_brake_material := _mat(Color(0.42,0.018,0.012),0.25,0.0)
		traffic_brake_material.emission_enabled = true
		traffic_brake_material.emission = Color(1.0,0.018,0.006)
		traffic_brake_material.emission_energy_multiplier = 0.35
		for lx in [-0.62,0.62]:
			_box(npc,Vector3(0.34,0.14,0.06),Vector3(lx,0.72,2.03),traffic_brake_material,"Traffic brake light")
		traffic_brake_materials.append(traffic_brake_material)
		traffic_cars.append(npc)
		var initial_traffic_speed := randf_range(8.0, 20.0)
		traffic_speeds.append(initial_traffic_speed)
		traffic_current_speeds.append(initial_traffic_speed)

func _build_parked_cars() -> void:
	# A small set of static curbside cars adds believable Paris street life
	# without physics bodies or per-frame processing on mobile devices.
	var paints := [
		Color(0.72,0.08,0.045), Color(0.12,0.20,0.30),
		Color(0.78,0.76,0.68), Color(0.12,0.13,0.14),
		Color(0.62,0.55,0.42), Color(0.16,0.34,0.28)
	]
	var dark := _mat(Color(0.025,0.032,0.04),0.28,0.18)
	var glass := _mat(Color(0.045,0.095,0.13),0.16,0.38)
	var chrome := _mat(Color(0.42,0.44,0.45),0.3,0.78)
	var headlamp := _mat(Color(0.82,0.88,0.92),0.22,0.12)
	var tail_lamp := _mat(Color(0.48,0.018,0.012),0.24,0.0)
	# Parked vehicles alternate sides and stay clear of the moving traffic lanes.
	for i in range(12):
		var parked := Node3D.new()
		var side := -1.0 if i % 2 == 0 else 1.0
		var z := -72.0 - float(i) * 112.0
		parked.name = "Paris parked car %02d" % (i + 1)
		parked.position = Vector3(side * 7.15,0.0,z)
		add_child(parked)
		var paint := _mat(paints[i % paints.size()],0.32,0.42)
		var body := _box(parked,Vector3(1.78,0.62,4.15),Vector3(0,0.68,0),paint,"Parked car body")
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cabin := _box(parked,Vector3(1.48,0.66,2.02),Vector3(0,1.28,-0.02),glass,"Parked car cabin")
		cabin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_box(parked,Vector3(1.52,0.08,1.86),Vector3(0,1.63,-0.02),paint,"Parked car roof")
		for wx in [-0.91,0.91]:
			for wz in [-1.28,1.28]:
				var wheel := _cylinder(parked,0.34,0.20,Vector3(wx,0.37,wz),dark)
				wheel.rotation.z = PI/2
				wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var hub := _cylinder(parked,0.15,0.215,Vector3(wx * 1.01,0.37,wz),chrome)
				hub.rotation.z = PI/2
				hub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for lx in [-0.62,0.62]:
			_box(parked,Vector3(0.32,0.13,0.055),Vector3(lx,0.72,-2.10),headlamp,"Parked car headlamp")
			_box(parked,Vector3(0.34,0.15,0.06),Vector3(lx,0.72,2.10),tail_lamp,"Parked car tail lamp")
		_box(parked,Vector3(0.72,0.12,0.035),Vector3(0,0.55,2.14),chrome,"Rear number plate")
		# Slim curbside parking-bay end marks.
		var bay_mark := _mat(Color(0.78,0.80,0.78),0.9,0.0)
		_box(self,Vector3(1.95,0.025,0.14),Vector3(side * 7.15,0.018,z - 2.55),bay_mark,"Parking bay front mark")
		_box(self,Vector3(1.95,0.025,0.14),Vector3(side * 7.15,0.018,z + 2.55),bay_mark,"Parking bay rear mark")

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 70
	camera.position = Vector3(0,camera_follow_distance * 0.48,camera_follow_distance)
	add_child(camera)
	camera.look_at(car.global_position + Vector3(0,1.0,-camera_follow_distance * 0.75), Vector3.UP)
	camera.current = true

func _update_camera(delta: float) -> void:
	# Orbit freely around the car; preserve the chosen angle and zoom while driving.
	var orbit_angle := car.rotation.y + camera_orbit_yaw
	var horizontal_distance := cos(camera_orbit_pitch) * camera_follow_distance
	var vertical_offset := 1.0 + sin(camera_orbit_pitch) * camera_follow_distance
	var offset := Vector3(sin(orbit_angle) * horizontal_distance, vertical_offset, cos(orbit_angle) * horizontal_distance)
	camera.global_position = car.global_position + offset
	camera.fov = 70.0
	car.rotation.z = lerpf(car.rotation.z, -steering * clampf(absf(speed) / 30.0, 0.0, 1.0) * 0.075, minf(delta * 4.0, 1.0))
	camera.look_at(car.global_position + Vector3(0,1.0,0), Vector3.UP)

func _build_hud() -> void:
	touch_controls = CanvasLayer.new()
	add_child(touch_controls)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	touch_controls.add_child(root)
	hud_speed = Label.new()
	hud_speed.text = "000"
	hud_speed.add_theme_font_size_override("font_size",32)
	hud_speed.add_theme_color_override("font_color",Color.WHITE)
	hud_speed.position = Vector2(24,18)
	hud_speed.size = Vector2(112,42)
	root.add_child(hud_speed)
	var speed_unit := Label.new()
	speed_unit.text = "KM/H"
	speed_unit.add_theme_font_size_override("font_size",12)
	speed_unit.add_theme_color_override("font_color",Color(0.78,0.84,0.90))
	speed_unit.position = Vector2(27,55)
	root.add_child(speed_unit)
	hud_gear = Label.new()
	hud_gear.text = "N"
	hud_gear.add_theme_font_size_override("font_size",24)
	hud_gear.add_theme_color_override("font_color",Color(1.0,0.78,0.25))
	hud_gear.position = Vector2(145,24)
	hud_gear.size = Vector2(42,38)
	root.add_child(hud_gear)
	speed_bar = ProgressBar.new()
	speed_bar.position = Vector2(25,78)
	speed_bar.size = Vector2(170,9)
	speed_bar.min_value = 0
	speed_bar.max_value = 200
	speed_bar.value = 0
	speed_bar.show_percentage = false
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(1,1,1,0.18)
	bar_bg.set_corner_radius_all(5)
	speed_bar.add_theme_stylebox_override("background",bar_bg)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(1.0,0.70,0.12,0.95)
	bar_fill.set_corner_radius_all(5)
	speed_bar.add_theme_stylebox_override("fill",bar_fill)
	root.add_child(speed_bar)
	# Compact nitro meter in the upper-right HUD.
	nitro_label = Label.new()
	nitro_label.text = "NITRO"
	nitro_label.position = Vector2(-190, 82)
	nitro_label.size = Vector2(166, 20)
	nitro_label.anchor_left = 1.0
	nitro_label.anchor_right = 1.0
	nitro_label.add_theme_font_size_override("font_size", 12)
	nitro_label.add_theme_color_override("font_color", Color(0.78,0.84,0.90))
	root.add_child(nitro_label)
	nitro_bar = ProgressBar.new()
	nitro_bar.position = Vector2(-190, 104)
	nitro_bar.size = Vector2(166, 8)
	nitro_bar.anchor_left = 1.0
	nitro_bar.anchor_right = 1.0
	nitro_bar.min_value = 0
	nitro_bar.max_value = 100
	nitro_bar.value = 100
	nitro_bar.show_percentage = false
	root.add_child(nitro_bar)
	hud_notice = Label.new()
	hud_notice.text = "BRAKE!"
	hud_notice.visible = false
	hud_notice.add_theme_font_size_override("font_size", 30)
	hud_notice.add_theme_color_override("font_color", Color(1.0,0.22,0.12))
	hud_notice.position = Vector2(0, 112)
	hud_notice.size = Vector2(260, 48)
	hud_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hud_notice)
	time_of_day_label = Label.new()
	time_of_day_label.text = "12:00"
	time_of_day_label.position = Vector2(-100, 128)
	time_of_day_label.size = Vector2(76, 24)
	time_of_day_label.anchor_left = 1.0
	time_of_day_label.anchor_right = 1.0
	time_of_day_label.add_theme_font_size_override("font_size", 17)
	time_of_day_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.58))
	root.add_child(time_of_day_label)
	var title := Label.new()
	title.text = "PARIS  •  DRIVE"
	title.add_theme_font_size_override("font_size",18)
	title.add_theme_color_override("font_color",Color(1,0.82,0.28))
	title.position = Vector2(24,58)
	root.add_child(title)
	_add_button(root,"◀",Vector2(28,-112),Vector2(78,78),"left")
	_add_button(root,"▶",Vector2(118,-112),Vector2(78,78),"right")
	_add_button(root,"REV",Vector2(-300,-112),Vector2(88,78),"reverse")
	_add_button(root,"BRAKE",Vector2(-202,-112),Vector2(88,78),"brake")
	_add_button(root,"GAS",Vector2(-104,-112),Vector2(88,78),"gas")
	_add_button(root,"NITRO",Vector2(-104,-202),Vector2(88,68),"nitro")
	_add_settings_menu(root)
	pause_button = Button.new()
	pause_button.text = "Ⅱ  PAUSE"
	pause_button.position = Vector2(24, 104)
	pause_button.size = Vector2(132, 46)
	pause_button.add_theme_font_size_override("font_size", 16)
	pause_button.add_theme_color_override("font_color", Color.WHITE)
	pause_button.add_theme_stylebox_override("normal", _button_style(Color(0.06,0.08,0.10,0.82)))
	pause_button.add_theme_stylebox_override("pressed", _button_style(Color(0.85,0.55,0.05,0.95)))
	pause_button.pressed.connect(_toggle_pause)
	root.add_child(pause_button)
	var camera_near := Button.new()
	camera_near.text = "CAM −"
	camera_near.position = Vector2(24, 158)
	camera_near.size = Vector2(88, 42)
	camera_near.add_theme_font_size_override("font_size", 14)
	camera_near.add_theme_stylebox_override("normal", _button_style(Color(0.06,0.08,0.10,0.82)))
	camera_near.pressed.connect(func(): camera_follow_distance = clampf(camera_follow_distance - 1.0, 4.0, 22.0); _save_settings())
	root.add_child(camera_near)
	var camera_far := Button.new()
	camera_far.text = "CAM +"
	camera_far.position = Vector2(120, 158)
	camera_far.size = Vector2(88, 42)
	camera_far.add_theme_font_size_override("font_size", 14)
	camera_far.add_theme_stylebox_override("normal", _button_style(Color(0.06,0.08,0.10,0.82)))
	camera_far.pressed.connect(func(): camera_follow_distance = clampf(camera_follow_distance + 1.0, 4.0, 22.0); _save_settings())
	root.add_child(camera_far)

func _add_button(parent: Control, caption: String, offset: Vector2, size: Vector2, action: String) -> void:
	var b := Button.new()
	b.text = caption
	b.size = size
	b.add_theme_font_size_override("font_size",20)
	b.add_theme_color_override("font_color",Color.WHITE)
	b.add_theme_stylebox_override("normal",_button_style(Color(0.06,0.08,0.10,0.82)))
	b.add_theme_stylebox_override("pressed",_button_style(Color(0.85,0.55,0.05,0.95)))
	if offset.x < 0:
		b.anchor_left = 1.0
		b.anchor_right = 1.0
	else:
		b.anchor_left = 0.0
		b.anchor_right = 0.0
	b.anchor_top = 1.0
	b.anchor_bottom = 1.0
	b.position = offset
	b.size = size
	# Raw touch IDs allow multiple mobile controls to be held simultaneously.
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(b)
	touch_action_buttons.append(b)
	touch_action_names.append(action)
	match action:
		"left":
			b.button_down.connect(func(): left_pressed = true)
			b.button_up.connect(func(): left_pressed = false)
		"right":
			b.button_down.connect(func(): right_pressed = true)
			b.button_up.connect(func(): right_pressed = false)
		"gas":
			b.button_down.connect(func(): throttle = true)
			b.button_up.connect(func(): throttle = false)
		"brake":
			b.button_down.connect(func(): braking = true)
			b.button_up.connect(func(): braking = false)
		"reverse":
			b.button_down.connect(func(): reverse_pressed = true)
			b.button_up.connect(func(): reverse_pressed = false)
		"nitro":
			b.button_down.connect(func(): nitro_pressed = true)
			b.button_up.connect(func(): nitro_pressed = false)

func _toggle_pause() -> void:
	game_paused = not game_paused
	if is_instance_valid(pause_button):
		pause_button.text = "▶ RESUME" if game_paused else "Ⅱ  PAUSE"
	if game_paused:
		active_touch_actions.clear()
		_refresh_touch_actions()

func _button_style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.corner_radius_top_left = 18
	s.corner_radius_top_right = 18
	s.corner_radius_bottom_left = 18
	s.corner_radius_bottom_right = 18
	s.border_width_left = 2
	s.border_width_right = 2
	s.border_width_top = 2
	s.border_width_bottom = 2
	s.border_color = Color(1,1,1,0.3)
	return s

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load("user://settings.cfg") == OK:
		quality_level = str(config.get_value("graphics", "quality", "high"))
		camera_follow_distance = float(config.get_value("camera", "distance", 10.5))
	camera_follow_distance = clampf(camera_follow_distance, 4.0, 22.0)
	if not ["low", "medium", "high", "ultra"].has(quality_level):
		quality_level = "high"

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("graphics", "quality", quality_level)
	config.set_value("camera", "distance", camera_follow_distance)
	config.save("user://settings.cfg")

func _apply_quality() -> void:
	var viewport := get_viewport()
	match quality_level:
		"low":
			viewport.scaling_3d_scale = 0.70
			viewport.msaa_3d = Viewport.MSAA_DISABLED
			sun_light.shadow_enabled = false
			world_environment.environment.fog_enabled = false
			world_environment.environment.ambient_light_energy = 0.8
		"medium":
			viewport.scaling_3d_scale = 0.82
			viewport.msaa_3d = Viewport.MSAA_2X
			sun_light.shadow_enabled = true
			world_environment.environment.fog_enabled = true
			world_environment.environment.fog_density = 0.0012
			world_environment.environment.ambient_light_energy = 0.7
		"high":
			viewport.scaling_3d_scale = 1.0
			viewport.msaa_3d = Viewport.MSAA_2X
			sun_light.shadow_enabled = true
			world_environment.environment.fog_enabled = true
			world_environment.environment.fog_density = 0.0018
			world_environment.environment.ambient_light_energy = 0.65
		"ultra":
			viewport.scaling_3d_scale = 1.0
			viewport.msaa_3d = Viewport.MSAA_4X
			sun_light.shadow_enabled = true
			world_environment.environment.fog_enabled = true
			world_environment.environment.fog_density = 0.0022
			world_environment.environment.ambient_light_energy = 0.72
	_save_settings()

func _add_settings_menu(root: Control) -> void:
	var open_button := Button.new()
	open_button.text = "⚙  SETTINGS"
	open_button.position = Vector2(-190, 24)
	open_button.size = Vector2(166, 48)
	open_button.anchor_left = 1.0
	open_button.anchor_right = 1.0
	open_button.add_theme_font_size_override("font_size", 16)
	open_button.add_theme_color_override("font_color", Color.WHITE)
	open_button.add_theme_stylebox_override("normal", _button_style(Color(0.06,0.08,0.10,0.86)))
	open_button.add_theme_stylebox_override("pressed", _button_style(Color(0.85,0.55,0.05,0.95)))
	root.add_child(open_button)

	settings_panel = PanelContainer.new()
	settings_panel.position = Vector2(-294, 82)
	settings_panel.size = Vector2(270, 320)
	settings_panel.anchor_left = 1.0
	settings_panel.anchor_right = 1.0
	settings_panel.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035,0.05,0.07,0.96)
	panel_style.border_color = Color(0.9,0.62,0.12,0.95)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(16)
	panel_style.content_margin_left = 14
	panel_style.content_margin_right = 14
	panel_style.content_margin_top = 12
	panel_style.content_margin_bottom = 12
	settings_panel.add_theme_stylebox_override("panel", panel_style)
	root.add_child(settings_panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	settings_panel.add_child(content)
	var heading := Label.new()
	heading.text = "GRAPHICS QUALITY"
	heading.add_theme_font_size_override("font_size", 19)
	heading.add_theme_color_override("font_color", Color(1.0,0.78,0.28))
	content.add_child(heading)
	var hint := Label.new()
	hint.text = "Choose the best balance for your phone"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.78,0.82,0.86))
	content.add_child(hint)
	for level in ["low", "medium", "high", "ultra"]:
		var quality_button := Button.new()
		quality_button.text = level.to_upper() + ("   ✓" if quality_level == level else "")
		quality_button.custom_minimum_size = Vector2(0, 38)
		quality_button.add_theme_font_size_override("font_size", 15)
		quality_button.add_theme_color_override("font_color", Color.WHITE)
		quality_button.add_theme_stylebox_override("normal", _button_style(Color(0.12,0.15,0.18,0.98)))
		quality_button.add_theme_stylebox_override("pressed", _button_style(Color(0.78,0.48,0.06,1.0)))
		quality_button.pressed.connect(_select_quality.bind(level))
		content.add_child(quality_button)
	var close_button := Button.new()
	close_button.text = "CLOSE"
	close_button.custom_minimum_size = Vector2(0, 34)
	close_button.pressed.connect(func(): settings_panel.visible = false)
	content.add_child(close_button)
	open_button.pressed.connect(func(): settings_panel.visible = not settings_panel.visible)

func _select_quality(level: String) -> void:
	quality_level = level
	_apply_quality()
	var content := settings_panel.get_child(0) as VBoxContainer
	for i in range(4):
		var quality_button := content.get_child(i + 2) as Button
		var option: String = ["low", "medium", "high", "ultra"][i]
		quality_button.text = option.to_upper() + ("   ✓" if quality_level == option else "")
	settings_panel.visible = true
