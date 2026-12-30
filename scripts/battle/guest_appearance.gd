extends RefCounted
## Presentation-only palette variants. The original walk/eat/expression atlases and their
## frame spacing/anchors remain the sole artwork; no game state or random generator is used.
const PALETTE_SHADER: Shader=preload("res://assets/guests/guest_palette.gdshader")
const VARIANT_COUNT:int=4
# source HSV selection: hue center/radius, saturation min/max; and value min/max.
# Each alternative has separate body and dress HSV (hue offset, saturation scale,
# value scale). These are art palettes, not character traits.
const PALETTES:Dictionary={
	"moon_rabbit":{
		"body":Vector4(0.080,0.055,0.12,0.47),"body_v":Vector2(0.62,1.0),
		"dress":Vector4(0.680,0.120,0.20,1.0),"dress_v":Vector2(0.26,1.0),
		"names":["月白·紫蓝","雾灰·青绿","蜜杏·朱红","粉雪·葡紫"],
		"alternates":[[Vector3(0.49,0.62,0.83),Vector3(0.72,0.90,1.16)],[Vector3(0.015,1.72,0.91),Vector3(0.33,0.85,1.10)],[Vector3(0.84,0.48,0.98),Vector3(0.22,1.12,1.22)]]
	},
	"spring_spirit":{
		"body":Vector4(0.505,0.085,0.16,1.0),"body_v":Vector2(0.28,1.0),
		"dress":Vector4(0.195,0.062,0.35,1.0),"dress_v":Vector2(0.26,0.92),
		"names":["泉蓝·苔绿","翡翠·紫罗兰","靛泉·珊瑚","霞泉·金秋"],
		"alternates":[[Vector3(-0.145,0.95,0.98),Vector3(0.63,0.82,1.10)],[Vector3(0.145,0.87,0.98),Vector3(0.87,0.90,1.10)],[Vector3(0.31,0.58,1.02),Vector3(-0.075,0.88,1.18)]]
	},
	"ember_finch":{
		"body":Vector4(0.032,0.078,0.52,1.0),"body_v":Vector2(0.52,1.0),
		"dress":Vector4(0.900,0.072,0.24,0.83),"dress_v":Vector2(0.25,0.72),
		"names":["焰红·酒紫","金羽·靛蓝","玫羽·松绿","铜羽·焦茶"],
		"alternates":[[Vector3(0.075,0.90,1.02),Vector3(-0.25,0.95,1.13)],[Vector3(-0.077,0.88,1.02),Vector3(0.42,0.92,1.22)],[Vector3(0.016,0.56,0.82),Vector3(0.20,0.88,1.15)]]
	},
	"stone_ape":{
		"body":Vector4(0.910,0.095,0.10,0.49),"body_v":Vector2(0.23,0.78),
		"dress":Vector4(0.145,0.055,0.28,0.84),"dress_v":Vector2(0.28,0.79),
		"names":["紫岩·橄榄","青岩·靛青","栗岩·绛红","苔岩·群青"],
		"alternates":[[Vector3(-0.24,0.78,1.26),Vector3(0.32,0.90,1.15)],[Vector3(0.17,1.38,1.16),Vector3(-0.15,0.92,1.13)],[Vector3(0.36,0.82,1.19),Vector3(0.51,0.85,1.13)]]
	},
	"moss_spirit":{
		"body":Vector4(0.160,0.054,0.40,1.0),"body_v":Vector2(0.26,0.96),
		"dress":Vector4(0.425,0.12,0.17,0.85),"dress_v":Vector2(0.24,0.90),
		"names":["苔绿·青衣","枫叶·蓝袍","碧叶·紫袍","紫叶·金衣"],
		"alternates":[[Vector3(-0.105,0.97,1.10),Vector3(0.18,1.17,1.10)],[Vector3(0.22,0.88,1.02),Vector3(0.37,0.96,1.19)],[Vector3(0.55,0.83,1.16),Vector3(-0.25,1.15,1.18)]]
	},
	"sand_otter":{
		"body":Vector4(0.076,0.052,0.40,0.86),"body_v":Vector2(0.44,1.0),
		"dress":Vector4(0.560,0.125,0.19,1.0),"dress_v":Vector2(0.24,0.95),
		"names":["沙金·蓝巾","可可·紫巾","银沙·青玉","赤沙·绯金"],
		"alternates":[[Vector3(0.0,0.90,0.71),Vector3(0.25,0.91,1.18)],[Vector3(0.50,0.25,0.92),Vector3(-0.29,0.98,1.18)],[Vector3(-0.026,1.04,0.88),Vector3(0.42,1.00,1.12)]]
	}
}

# The renderer uses the original timeline in order (including earlier guests no longer
# visible), so the same identity is reconstructed in the same palette during observation.
# Per-species round-robin ensures that the first four different IDs each have different
# appearances, even when their entry ticks differ. The first ID's residue gives a stable
# varied offset without touching the simulator RNG.
static func allocate(events: Array) -> Dictionary:
	var result: Dictionary={}
	var next_by_species:Dictionary={}
	for e in events:
		if String(e.get("type",""))!="enter":continue
		var id:int=int(e.get("guest_id",-1))
		if id<0 or result.has(id):continue
		var species:String=String(e.get("species",""))
		if not PALETTES.has(species):continue
		var selected:int=int(next_by_species.get(species,posmod(id,VARIANT_COUNT)))
		result[id]=selected
		next_by_species[species]=posmod(selected+1,VARIANT_COUNT)
	return result

static func palette_name(species:String,variant:int)->String:
	if not PALETTES.has(species):return "原色"
	return String(PALETTES[species].names[posmod(variant,VARIANT_COUNT)])

static func material_for(species:String,variant:int)->ShaderMaterial:
	var material:=ShaderMaterial.new()
	material.shader=PALETTE_SHADER
	var index:int=posmod(variant,VARIANT_COUNT)
	if index==0 or not PALETTES.has(species):
		material.set_shader_parameter("palette_enabled",false)
		return material
	var palette:Dictionary=PALETTES[species]
	var colors:Array=palette.alternates[index-1]
	material.set_shader_parameter("palette_enabled",true)
	material.set_shader_parameter("body_hs",palette.body)
	material.set_shader_parameter("body_v",palette.body_v)
	material.set_shader_parameter("body_shift",colors[0])
	material.set_shader_parameter("dress_hs",palette.dress)
	material.set_shader_parameter("dress_v",palette.dress_v)
	material.set_shader_parameter("dress_shift",colors[1])
	return material
