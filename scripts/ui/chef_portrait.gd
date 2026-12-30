extends RefCounted
## Actual alpha bounds measured from the four delivered 512px portrait PNGs
## (alpha >= 10/255 plus 10–13px safe edge margin). No GPU pixel readback.
## Original four portrait compositions are untouched. Reuse each atlas by path.
const BOUNDS:Dictionary={
	"res://assets/chefs/Chef_Stone_portrait.png":Rect2(36,91,389,330),
	"res://assets/chefs/Chef_Plant_portrait.png":Rect2(71,121,290,272),
	"res://assets/chefs/Chef_Tide_portrait.png":Rect2(145,112,271,291),
	"res://assets/chefs/Chef_Ember_portrait.png":Rect2(106,122,249,287)
}
static var _cache:Dictionary={}

static func tight_texture(source:Texture2D)->Texture2D:
	if source==null:return null
	var path:String=source.resource_path
	if not BOUNDS.has(path):return source
	if _cache.has(path):return _cache[path]
	var bounds:Rect2=BOUNDS[path]
	var factor:Vector2=source.get_size()/512.0
	var atlas:=AtlasTexture.new()
	atlas.atlas=source
	atlas.region=Rect2(bounds.position*factor,bounds.size*factor)
	atlas.filter_clip=true
	_cache[path]=atlas
	return atlas
