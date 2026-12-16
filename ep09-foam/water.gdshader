// 第 9 集：浪尖的白沫。
// 浪峰附近，水被擠在一起（第 5 集的浮標在浪峰附近擠成一團）；擠得越緊，越容易起泡沫。
// 泡沫的形狀來自一張泡泡貼圖：泡沫越多的地方，門檻越低，小泡泡就長大、連成一片。
// 岸邊水很淺的地方，浪打上來也會起泡沫（水的厚度用第 8 集的方法算）。
shader_type spatial;
render_mode depth_draw_always;   // 讀了畫面以後，水會被放到「透明」那一輪畫，這行讓它還是會擋住後面的東西

uniform vec3 deep_color : source_color = vec3(0.02, 0.13, 0.22);    // 浪谷的顏色
uniform vec3 crest_color : source_color = vec3(0.07, 0.32, 0.42);   // 浪峰的顏色
uniform vec3 absorption = vec3(0.45, 0.09, 0.06);   // 光每走 1 公尺，紅、綠、藍各被水吃掉多少（紅最多）
uniform float murkiness = 0.15;                     // 水有多混濁：越大，越快看不到底

// 泡沫
uniform sampler2D foam_texture : hint_default_black, filter_linear_mipmap, repeat_enable;  // 泡泡的形狀（黑白圖，白的是泡泡）
uniform vec3 foam_color : source_color = vec3(0.92, 0.95, 0.97);    // 泡沫的顏色
uniform float foam_size = 6.0;                      // 泡沫貼圖每一格幾公尺
uniform vec2 foam_flow = vec2(0.05, 0.02);          // 泡沫貼圖每秒滑動幾格（泡泡慢慢漂走）
uniform float foam_start : hint_range(0.0, 1.0) = 0.2;   // 擠到多緊開始有泡沫
uniform float foam_full : hint_range(0.0, 1.0) = 0.65;   // 擠到多緊泡沫最多
uniform float shore_foam_width = 2.0;               // 水比這個淺（公尺）的岸邊會起泡沫
uniform float foam_softness = 0.15;                 // 泡泡的邊有多柔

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
varying float squeeze;     // 這裡的水被擠得多緊：0 是沒有擠，1 是擠到打結


// 一個 Gerstner 波（和第 5 集一樣）：位置 p 的水，在時間 t 被推到哪裡。
vec3 gerstner(vec4 wave, vec2 p, float t) {
	vec2 d = normalize(wave.xy);
	float k = 6.2831853 / wave.w;
	float c = sqrt(gravity / k);
	float f = k * (dot(d, p) - c * t);
	float a = wave.z / k;
	return vec3(d.x * a * cos(f), a * sin(f), d.y * a * cos(f));
}


// 一個波在這裡把水擠得多緊：陡度 × sin(f)。
// 浪峰（sin 是 1）擠得最緊，剛好等於陡度；浪谷（sin 是 -1）反而被拉開。
float gerstner_squeeze(vec4 wave, vec2 p, float t) {
	vec2 d = normalize(wave.xy);
	float k = 6.2831853 / wave.w;
	float c = sqrt(gravity / k);
	float f = k * (dot(d, p) - c * t);
	return wave.z * sin(f);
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

	// 外積：找出同時垂直兩個斜面的方向，就是法線（表面朝向哪裡）
	NORMAL = normalize(cross(next_z - here, next_x - here));

	// 三個波各擠了多少，加起來
	squeeze = 0.0;
	for (int i = 0; i < 3; i++) {
		squeeze += gerstner_squeeze(waves[i], p, TIME);
	}

	VERTEX += here;
	height = here.y;
	world_xz = world.xz + here.xz;
}


void fragment() {
	// Fresnel（第 7 集）：正對著看反射 2%，貼著看 100%
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);

	// 光在水裡走了幾公尺（第 8 集）
	float depth = texture(depth_texture, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float behind_distance = -behind.z / behind.w;
	float water_distance = -VERTEX.z;
	float thickness = max(behind_distance - water_distance, 0.0);

	// 看得到水底、水最先吃掉紅光（第 8 集）
	float murk = 1.0 - exp(-thickness * murkiness);
	vec3 bottom = texture(screen_texture, SCREEN_UV).rgb * exp(-absorption * thickness);
	float t = clamp(height / (2.0 * height_range) + 0.5, 0.0, 1.0);
	vec3 water_color = mix(deep_color, crest_color, t);
	vec3 seen = mix(bottom, water_color, murk);

	// 這裡該有多少泡沫：浪峰擠得緊的地方，還有很淺的岸邊
	float crest_foam = smoothstep(foam_start, foam_full, squeeze);
	float shore_foam = 1.0 - smoothstep(0.0, shore_foam_width, thickness);
	float amount = max(crest_foam, shore_foam);

	// 泡沫的形狀：讀泡泡貼圖（用世界座標鋪，每 foam_size 公尺一格，慢慢漂走）
	float bubbles = texture(foam_texture, world_xz / foam_size + foam_flow * TIME).r;
	// 泡沫越多，門檻越低：一開始只有最亮的泡泡露出來，越多越連成一片
	float foam = smoothstep(1.0 - amount, 1.0 - amount + foam_softness, bubbles) * amount;

	// 水：反射越多，看到水裡的東西越少；泡沫蓋住的地方看不到水
	EMISSION = seen * (1.0 - fresnel) * (1.0 - foam);
	// 泡沫是浮在水上的白色東西，會被太陽照亮，所以放在 ALBEDO
	ALBEDO = foam_color * foam;
	METALLIC = 0.0;
	SPECULAR = mix(specular, 0.2, foam);
	ROUGHNESS = mix(roughness, 0.9, foam);   // 泡沫是粗糙的，不像鏡子
	NORMAL_MAP = texture(ripple_texture, world_xz / ripple_size + ripple_flow * TIME).rgb;
}
