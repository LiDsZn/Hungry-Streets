extends RefCounted
## Tight alpha bounds of delivered dish PNGs, measured offline with safe margins.
## Board-only crop: leaves the full original illustrations and card art untouched.
const BOUNDS:Dictionary={
	"baihuami":Rect2(86,36,338,439),
	"baihuapan":Rect2(48,131,416,337),
	"baiweijiaomu":Rect2(19,51,467,407),
	"bingjingpinpan":Rect2(35,79,441,354),
	"biyuniang":Rect2(49,38,414,431),
	"chenniang":Rect2(71,17,371,476),
	"chiluhuozhong":Rect2(95,35,321,440),
	"chilushengyan":Rect2(37,80,439,389),
	"cuixiangjing":Rect2(29,48,453,427),
	"fenglingchuan":Rect2(35,58,442,396),
	"guihuabing":Rect2(35,66,441,379),
	"guimisu":Rect2(56,139,398,328),
	"hongtaodunyang":Rect2(36,83,441,346),
	"houxixingzi":Rect2(34,19,447,471),
	"huachaoyan":Rect2(80,23,350,445),
	"huagao":Rect2(47,153,422,315),
	"huanhuohuiguoxiang":Rect2(71,36,371,440),
	"jielixiangcao":Rect2(43,37,426,438),
	"jingquanzhu":Rect2(91,35,332,441),
	"jiuzaoyan":Rect2(29,88,456,381),
	"kaishitang":Rect2(43,52,426,417),
	"kaozaojianbing":Rect2(48,151,416,318),
	"linxichun":Rect2(27,19,457,474),
	"liuliyan":Rect2(24,69,461,400),
	"liuxiangfeng":Rect2(37,17,453,476),
	"liuxingtang":Rect2(48,41,414,436),
	"luhuobing":Rect2(45,178,425,291),
	"luxindadun":Rect2(36,49,441,411),
	"luxinnongsuoye":Rect2(77,24,359,445),
	"lvmaibing":Rect2(35,80,443,350),
	"milujinggeng":Rect2(34,73,442,367),
	"mizhili":Rect2(34,73,443,365),
	"mulutuan":Rect2(34,97,444,317),
	"nuanguolu":Rect2(59,19,388,474),
	"qiancengyunta":Rect2(57,34,397,444),
	"qianluxiang":Rect2(112,36,287,440),
	"qinglugeng":Rect2(61,95,387,373),
	"qingquangeng":Rect2(53,105,408,362),
	"qionghuashuangsu":Rect2(43,99,425,366),
	"shiweixiang":Rect2(53,32,409,461),
	"shuangzhanhui":Rect2(35,82,443,347),
	"shunchaoxiang":Rect2(21,32,471,451),
	"suanqingjiaoxiang":Rect2(23,19,466,470),
	"suanweifen":Rect2(33,65,444,403),
	"tianxiangnianglu":Rect2(18,23,476,472),
	"tongweixunxiang":Rect2(77,36,359,440),
	"tongxizhaomuxiang":Rect2(79,27,353,442),
	"wanluquanxi":Rect2(36,77,440,357),
	"wuquanmian":Rect2(37,35,437,443),
	"xiaohuojinghua":Rect2(97,25,317,444),
	"xingheyan":Rect2(34,77,443,357),
	"xingmianjiaomu":Rect2(52,20,410,475),
	"xingxiegao":Rect2(34,78,442,357),
	"xingxiehuiguoxiang":Rect2(62,36,386,440),
	"xuelugao":Rect2(43,68,425,401),
	"xunyepinpan":Rect2(34,76,443,360),
	"xuxingdun":Rect2(34,50,443,413),
	"yingyuebaiweiguo":Rect2(33,66,445,379),
	"yinzaotanfen":Rect2(18,45,477,421),
	"yueguikaoyu":Rect2(34,80,444,353),
	"yuetanliangfen":Rect2(34,95,443,322),
	"yuluzhenglu":Rect2(34,112,444,287),
	"yunqichaxi":Rect2(34,59,443,394),
	"yunzhilao":Rect2(35,80,442,351),
	"zaibeicanxiang":Rect2(113,24,286,445),
	"zhenyaoyaoyanxiang":Rect2(37,48,438,414),
	"zhimaibao":Rect2(36,71,440,369),
	"zhuixiangzi":Rect2(33,19,450,473),
}
static var _cache:Dictionary={}

static func texture(id:String,source:Texture2D)->Texture2D:
	if source==null or not BOUNDS.has(id):return source
	if _cache.has(id):return _cache[id]
	var bounds:Rect2=BOUNDS[id]
	var factor:Vector2=source.get_size()/512.0
	var atlas:=AtlasTexture.new()
	atlas.atlas=source
	atlas.region=Rect2(bounds.position*factor,bounds.size*factor)
	atlas.filter_clip=true
	_cache[id]=atlas
	return atlas
