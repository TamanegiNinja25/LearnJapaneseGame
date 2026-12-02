extends RefCounted
class_name KanjiRecognizer
## Handwriting search (辞書 › 書いて探す): ranks characters by how closely their KanjiVG strokes
## match the strokes drawn so far. Pure functions; the dictionary screen supplies the data.
##
## Both the drawing and each model are scaled to their own bounding box (so size and position on
## the pad do not matter), every stroke is resampled to POINTS points, and strokes are compared in
## order. Characters whose stroke count is far from the drawing are skipped; a different count
## costs STROKE_PENALTY per stroke.

const POINTS := 12
const STROKE_PENALTY := 22.0
const MAX_COUNT_DIFF := 2

## Normalised models, built once: ch -> Array[PackedVector2Array].
static var _cache: Dictionary = {}


## Scale strokes so their bounding box fits a 109 box (aspect kept, centred) and resample them.
static func normalise(strokes: Array) -> Array[PackedVector2Array]:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for s: PackedVector2Array in strokes:
		for p in s:
			lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
			hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var out: Array[PackedVector2Array] = []
	if strokes.is_empty():
		return out
	var span := maxf(maxf(hi.x - lo.x, hi.y - lo.y), 8.0)
	var k := 109.0 / span
	var offset := (Vector2(109, 109) - (hi - lo) * k) * 0.5
	for s: PackedVector2Array in strokes:
		var moved := PackedVector2Array()
		for p in s:
			moved.append((p - lo) * k + offset)
		out.append(StrokeMatch.resample(moved, POINTS))
	return out


## Lower is closer. [param a] and [param b] are normalised stroke lists.
static func distance(a: Array[PackedVector2Array], b: Array[PackedVector2Array]) -> float:
	var shared := mini(a.size(), b.size())
	if shared == 0:
		return INF
	var total := 0.0
	for i in shared:
		var sa := a[i]
		var sb := b[i]
		var d := 0.0
		for j in POINTS:
			d += sa[j].distance_to(sb[j])
		total += d / POINTS
	return total / shared + STROKE_PENALTY * absi(a.size() - b.size())


## The [param limit] closest characters to [param drawn] among [param models]
## (ch -> Array[PackedVector2Array] in the 109 box), best first.
static func rank(drawn: Array, models: Dictionary, limit: int = 10) -> Array[String]:
	var mine := normalise(drawn)
	var scored: Array = []
	if mine.is_empty():
		return []
	for ch: String in models:
		var m: Array = models[ch]
		if absi(m.size() - mine.size()) > MAX_COUNT_DIFF:
			continue
		if not _cache.has(ch):
			_cache[ch] = normalise(m)
		scored.append([distance(mine, _cache[ch]), ch])
	scored.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var out: Array[String] = []
	for row in scored.slice(0, limit):
		out.append(row[1])
	return out


## Characters containing every component in [param parts], fewest strokes first.
## [param parts_of] maps ch -> Array of components; [param stroke_count] maps ch -> int.
static func with_parts(parts: Array, parts_of: Dictionary, stroke_count: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if parts.is_empty():
		return out
	for ch: String in parts_of:
		var mine: Array = parts_of[ch]
		var ok := true
		for p in parts:
			if p not in mine:
				ok = false
				break
		if ok:
			out.append(ch)
	out.sort_custom(func(x: String, y: String) -> bool:
		var a := int(stroke_count.get(x, 99))
		var b := int(stroke_count.get(y, 99))
		return a < b if a != b else x < y)
	return out
