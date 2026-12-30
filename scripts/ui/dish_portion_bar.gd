extends RefCounted
## Functional HUD only: every displayed cell represents one authoritative serving.
## A bounded width plus balanced wrapping keeps large dishes legible; no count cap.
const ROW_CELL_LIMIT := 12
const MAX_ROW_WIDTH := 69.0
const CELL_MAX_WIDTH := 26.0
const MEDALLION_SIZE := 34.0
const JOIN_OVERLAP := 1.0
const CELL_GAP := 1.7
const FRAME_PADDING := 1.6
const ROW_GAP := 1.2
const OWN_FILL := Color("#63e583")
const OPPONENT_FILL := Color("#ff7079")
const EMPTY_FILL := Color("#53505e")
const FRAME_FILL := Color("#211c2c")

static func build(parent:Node,remaining:int,capacity:int,own:bool,bottom_center:Vector2)->Control:
	var bar:=Control.new()
	bar.name="DishPortions"
	bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bar.z_index=1
	var total:int=maxi(remaining,capacity)
	total=maxi(0,total)
	remaining=clampi(remaining,0,total)
	var rows:int=ceili(float(total)/ROW_CELL_LIMIT)
	var cells_per_row:int=ceili(float(total)/maxi(1,rows))
	bar.set_meta("portions",remaining)
	bar.set_meta("capacity",total)
	bar.set_meta("side","own" if own else "opponent")
	bar.set_meta("rows",rows)
	parent.add_child(bar)
	if rows==0:
		bar.position=bottom_center+Vector2(MEDALLION_SIZE*0.5-JOIN_OVERLAP,-MEDALLION_SIZE*0.5)
		return bar
	# With a 12-cell row the individually drawn segments remain legible at
	# 1280x720. The left circular level badge and row share one dark joint.
	var segment_width:float=minf(CELL_MAX_WIDTH,(MAX_ROW_WIDTH-FRAME_PADDING*2.0-CELL_GAP*float(cells_per_row-1))/float(cells_per_row))
	var row_height:float=10.0 if rows==1 else 6.4
	var height:float=float(rows)*row_height+float(rows-1)*ROW_GAP
	var row_width:float=FRAME_PADDING*2.0+cells_per_row*segment_width+maxi(0,cells_per_row-1)*CELL_GAP
	var group_width:float=MEDALLION_SIZE+row_width-JOIN_OVERLAP
	var group_height:float=maxf(height,MEDALLION_SIZE)
	bar.size=Vector2(row_width,height)
	bar.position=bottom_center+Vector2(-group_width*0.5+MEDALLION_SIZE-JOIN_OVERLAP,-group_height*0.5-height*0.5)
	var frame_style:=StyleBoxFlat.new()
	frame_style.bg_color=FRAME_FILL
	frame_style.set_corner_radius_all(2)
	var i:int=0
	for row:int in range(rows):
		var count:int=mini(cells_per_row,total-i)
		var panel:=Panel.new()
		panel.name="PortionRow_%s"%row
		panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
		panel.add_theme_stylebox_override("panel",frame_style)
		var width:float=FRAME_PADDING*2.0+count*segment_width+maxi(0,count-1)*CELL_GAP
		bar.add_child(panel)
		panel.position=Vector2(0,row*(row_height+ROW_GAP))
		panel.size=Vector2(width,row_height)
		for column:int in range(count):
			var cell:=ColorRect.new()
			cell.name="PortionCell_%s"%i
			cell.mouse_filter=Control.MOUSE_FILTER_IGNORE
			var filled:bool=i<remaining
			cell.color=(OWN_FILL if own else OPPONENT_FILL) if filled else EMPTY_FILL
			cell.set_meta("filled",filled)
			cell.set_meta("index",i)
			panel.add_child(cell)
			cell.position=Vector2(FRAME_PADDING+column*(segment_width+CELL_GAP),1.25)
			cell.size=Vector2(segment_width,row_height-2.5)
			i+=1
	return bar

# Medallion is tangent to the portion rows and shares their vertical center.
static func medallion_rect(bar:Control)->Rect2:
	return Rect2(bar.position+Vector2(JOIN_OVERLAP-MEDALLION_SIZE,(bar.size.y-MEDALLION_SIZE)*0.5),Vector2.ONE*MEDALLION_SIZE)
