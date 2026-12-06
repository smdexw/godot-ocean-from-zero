// 第 8 集：岸邊的水為什麼是綠的：透明、深度與淺水。
// 水會吃掉光，而且最先吃掉紅光：光在水裡走得越遠，紅色越少，剩下綠和藍。
// 所以透過淺水看沙子是藍綠色；水再深一點就看不到底，只剩深藍色。
shader_type spatial;
render_mode depth_draw_always;   // 讀了畫面以後，水會被放到「透明」那一輪畫，這行讓它還是會擋住後面的東西

uniform vec3 deep_color : source_color = vec3(0.02, 0.13, 0.22);    // 浪谷的顏色
uniform vec3 crest_color : source_color = vec3(0.07, 0.32, 0.42);   // 浪峰的顏色
uniform vec3 absorption = vec3(0.45, 0.09, 0.06);   // 光每走 1 公尺，紅、綠、藍各被水吃掉多少（紅最多）
uniform float murkiness = 0.15;                     // 水有多混濁：越大，越快看不到底

// Godot 準備好的兩張圖：畫面的顏色、畫面的深度（水畫上去之前）
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, filter_linear_mipmap;

// 每一個波：x、y 是方向，z 是陡度（0 到 1），w 是波長（公尺）
// 數字填在 ShaderMaterial 的 Shader Parameters → Waves，要和 buoys.gd 一樣
uniform vec4 waves[3];
uniform float gravity = 9.8;                         // 重力：每秒 9.8 公尺
uniform vec2 waves_origin = vec2(0.0, -26.0);       // 浮標方陣的中心（Buoys 節點的位置）
uniform float height_range = 1.4;                   // 浪大概有多高，用來把高度換成顏色
uniform float roughness : hint_range(0.0, 1.0) = 0.05;  // 越小越像鏡子，太陽的亮點越小越亮
uniform float specular : hint_range(0.0, 1.0) = 0.35;   // 反射有多強：0.35 剛好是水（正對著看反射 2%）
uniform sampler2D ripple_texture : hint_normal;     // 細小波紋的法線貼圖
uniform float ripple_size = 20.0;                   // 波紋貼圖每一格幾公尺
uniform vec2 ripple_flow = vec2(0.1, 0.0);          // 波紋每秒滑動幾格
uniform float neighbor_step = 0.1;                  // 算法線時，往旁邊看多遠（公尺）

varying float height;      // 這裡的浪有多高
varying vec2 world_xz;     // 這裡在世界中的位置（公尺）


// 一個 Gerstner 波（和第 5 集一樣）：位置 p 的水，在時間 t 被推到哪裡。
vec3 gerstner(vec4 wave, vec2 p, float t) {
	vec2 d = normalize(wave.xy);
	float k = 6.2831853 / wave.w;
	float c = sqrt(gravity / k);
	float f = k * (dot(d, p) - c * t);
	float a = wave.z / k;
	return vec3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f));
}


// 三個波加起來：位置 p 的水總共被推了多少。
vec3 wave_offset(vec2 p, float t) {
	vec3 offset = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		offset += gerstner(waves[i], p, t);
	}
	return offset;
}


void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = world.xz - waves_origin;
	vec3 here = wave_offset(p, TIME);           // 這個頂點被推到哪裡

	// 看看鄰居：往 x 和 z 各走一小步，那裡的水被推到哪裡
	float e = neighbor_step;
	vec3 next_x = vec3(e, 0.0, 0.0) + wave_offset(p + vec2(e, 0.0), TIME);
	vec3 next_z = vec3(0.0, 0.0, e) + wave_offset(p + vec2(0.0, e), TIME);

	// 從這裡指向鄰居的兩個方向，就是水面在這裡的兩個斜面
	vec3 along_x = next_x - here;
	vec3 along_z = next_z - here;

	// 外積：找出同時垂直兩個斜面的方向，就是法線（表面朝向哪裡）
	NORMAL = normalize(cross(along_z, along_x));

	VERTEX += here;
	height = here.y;
	world_xz = world.xz + here.xz;
}


void fragment() {
	// Fresnel（第 7 集）：正對著看反射 2%，貼著看 100%
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);

	// 水底下的東西離相機多遠：從深度圖讀出來，換算成公尺
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float behind_distance = -behind.z / behind.w;
	// 水面離相機多遠（VERTEX 在 fragment() 裡是相機座標）
	float water_distance = -VERTEX.z;
	// 兩個相減：光在水裡走了幾公尺
	float thickness = max(behind_distance - water_distance, 0.0);

	// 水越厚越看不到底：0 是清澈見底，1 是完全看不到
	float murk = 1.0 - exp(-thickness * murkiness);

	// 水底下的畫面（沙子、浮標）；光穿過水，紅色被吃掉最多，所以變成藍綠色
	vec3 bottom = texture(screen_texture, SCREEN_UV).rgb;
	vec3 tint = exp(-absorption * thickness);
	bottom *= tint;

	// 水本身的顏色（深的地方看到的就是它，浪峰再亮一點）；水越厚，水底越被它蓋掉
	float t = clamp(height / (2.0 * height_range) + 0.5, 0.0, 1.0);
	vec3 water_color = mix(deep_color, crest_color, t);
	vec3 seen = mix(bottom, water_color, murk);

	// 反射越多，看到水裡的東西越少；天空的反射交給 Godot
	EMISSION = seen * (1.0 - fresnel);
	ALBEDO = vec3(0.0);
	METALLIC = 0.0;
	SPECULAR = specular;
	ROUGHNESS = roughness;
	NORMAL_MAP = texture(ripple_texture, world_xz / ripple_size + ripple_flow * TIME).rgb;
}
