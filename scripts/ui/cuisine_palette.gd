extends RefCounted
## Style the approved dish shell's blue textile, preserving the art's gold and paper.
const SHELL_SHADER = preload("res://scripts/ui/cuisine_palette.gdshader")
const CUISINE_RGB := {
	"赤炉": Vector3(1.0,0.51,0.14),
	"云都": Vector3(0.20,0.94,0.58),
	"星野": Vector3(0.78,0.39,1.0),
}
const LABEL_COLORS := {
	"赤炉": Color("#ffb556"), "镜湖": Color("#8bc9ff"),
	"云都": Color("#78e5b2"), "星野": Color("#dbb6ff")
}
static func apply_shell(node:TextureRect, card:Dictionary)->void:
	if str(card.get("kind",card.get("category","")))!="dish":return
	var cuisine:String=str(card.get("cuisine",""))
	node.set_meta("cuisine",cuisine)
	if not CUISINE_RGB.has(cuisine):return
	var material:=ShaderMaterial.new()
	material.shader=SHELL_SHADER
	material.set_shader_parameter("cuisine_rgb",CUISINE_RGB[cuisine])
	node.material=material

static func accent(cuisine:String)->Color:
	return LABEL_COLORS.get(cuisine,Color("#fff0d2"))
