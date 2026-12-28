extends RefCounted
## Continuous, lightweight visual-only idle poses. Source PNGs stay unchanged.
## Coordinates (u,v) are normalized to the original texture rectangle.
## All ground-bound profiles have a fixed bottom edge.

const FLIGHT := ["zel","roz","ghost","looha","looha2"]
const NPC_PROFILES := {
	"farmer":"worker", "kuznetz":"smith", "elf":"archer",
	"bandit":"bandit", "voin":"guard", "knyaz":"royal", "knyaginya":"royal",
	"wizard":"elder", "wizard2":"elder", "plemy_zel":"elder", "plemya_roz":"elder",
	"zombie":"undead", "vampire":"undead", "devil":"beast", "obez":"beast",
	"kaban":"boar", "hamster":"hamster", "slime":"slime",
	"zel":"fairy", "roz":"fairy", "ghost":"ghost",
	"looha":"flame", "looha2":"flame", "player":"player"
}
const COLS := 4
const ROWS := 5

static func phase_for(cell: Vector2i) -> float:
	return TAU * float(posmod(cell.x*53+cell.y*79+cell.x*cell.y*11,101))/101.0

static func profile(id: String) -> String:
	return NPC_PROFILES.get(id,"villager")

static func pose_offset(id: String, uv: Vector2, seconds: float, phase: float) -> Vector2:
	var u:=uv.x*2.0-1.0
	var v:=uv.y
	var high:=1.0-v
	var chest:=sin(PI*v)
	var t:=seconds+phase
	var breath:=sin(t*2.6)
	var sway:=sin(t*1.65)
	var edge:=u*absf(u)
	var offset:=Vector2(1.1*sway*high + 0.9*u*chest*breath, -1.8*breath*high)
	match profile(id):
		"player":
			offset*=0.65
		"worker":
			offset+=Vector2(0.9*edge*sin(t*1.8)*chest, 1.4*sin(t*1.8)*high)
		"smith":
			# Hammer hand and shoulders shift weight gently, without a whole-body hop.
			offset+=Vector2(2.1*maxf(u,0.0)*chest*sin(t*2.1), 2.4*maxf(u,0.0)*chest*sin(t*2.1))
		"archer":
			offset+=Vector2(1.6*edge*chest*sin(t*1.7), 0.7*chest*sin(t*2.0))
		"bandit":
			offset+=Vector2(2.5*sway*high, 1.2*sin(t*2.2+u)*high)
		"guard":
			offset*=0.65
			offset.x+=1.4*high*sin(t*1.3)
		"royal":
			offset*=0.65
			offset.x+=1.4*edge*chest*sin(t*1.6)
		"elder":
			offset+=Vector2(1.8*high*sin(t*1.4), 1.6*edge*chest*sin(t*1.4))
		"undead":
			offset+=Vector2(4.0*high*sin(t*1.9+v*0.8), 2.5*high*sin(t*1.9+u*1.3))
		"beast":
			offset+=Vector2(2.2*u*chest*sin(t*3.2), -2.1*high*sin(t*3.2))
		"boar":
			# Lean toward the snout, with a pronounced breathing flank.
			offset=Vector2(2.0*u*chest*sin(t*2.9), -2.0*high*sin(t*2.9)+2.4*maxf(-u,0.0)*high*sin(t*1.6))
		"hamster":
			var twitch:=pow(maxf(0.0,sin(t*1.4)),12.0)
			offset=Vector2(2.5*u*chest*sin(t*3.1), -2.7*high*sin(t*3.1)-2.0*twitch*high)
		"slime":
			var pulse:=sin(t*3.0)
			offset=Vector2(5.8*u*(0.25+0.75*chest)*pulse,-5.2*high*pulse)
			# Keep the bottom edge fixed; the body bulges above it.
			offset.x*=minf(1.0,high*5.0)
		"fairy":
			var flutter:=sin(t*13.0)
			offset=Vector2(2.4*sin(t*2.0)+4.0*edge*chest*flutter,-5.0-3.7*sin(t*3.0)+2.4*absf(u)*chest*flutter)
		"ghost":
			offset=Vector2(2.8*sin(t*1.9+v*1.8)+2.2*edge*chest*sin(t*2.4),-6.0-3.6*sin(t*2.2))
		"flame":
			# Living flames flicker in their crest while their bodies hover.
			offset=Vector2(3.4*high*sin(t*7.0+v*3.0)+2.6*edge*chest*sin(t*5.0),-4.0-3.0*sin(t*2.8)+2.8*high*sin(t*8.0+u*2.0))
	return offset

static func tint_for(id: String, tint: Color, seconds: float, phase: float) -> Color:
	var t:=seconds+phase
	if profile(id)=="flame":
		var flicker:=0.96+0.04*sin(t*8.0)+0.035*sin(t*13.0)
		return Color(tint.r*flicker,tint.g*flicker,tint.b*flicker,tint.a)
	if profile(id)=="ghost":
		return Color(tint.r,tint.g,tint.b,tint.a*(0.87+0.10*sin(t*2.2)))
	return tint

static func draw_pose(canvas: CanvasItem, texture: Texture2D, rect: Rect2, id: String, cell: Vector2i, seconds: float, tint: Color) -> void:
	# A shared mesh lattice lets the torso, hair and outer sleeves move
	# independently while maintaining contiguous texture coordinates.
	var phase:=phase_for(cell)
	var points:=PackedVector2Array()
	var uvs:=PackedVector2Array()
	var factor:=rect.size.x/91.0
	for y in range(ROWS+1):
		for x in range(COLS+1):
			var uv:=Vector2(float(x)/COLS,float(y)/ROWS)
			uvs.append(uv)
			points.append(rect.position+uv*rect.size+pose_offset(id,uv,seconds,phase)*factor)
	var colors:=PackedColorArray([tint_for(id,tint,seconds,phase)])
	for y in range(ROWS):
		for x in range(COLS):
			var a:=y*(COLS+1)+x
			var b:=a+1
			var c:=b+COLS+1
			var d:=a+COLS+1
			canvas.draw_polygon(PackedVector2Array([points[a],points[b],points[c],points[d]]),colors,PackedVector2Array([uvs[a],uvs[b],uvs[c],uvs[d]]),texture)
