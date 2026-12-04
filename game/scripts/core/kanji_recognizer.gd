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


## The parts to offer in 部品で探す, fewest strokes first. Before anything is picked: the
## [param cap] parts used by the most kanji (at least two). After a pick: every part of the
## kanji still matching, so rarer parts appear once they can narrow the search.
## [param part_strokes] maps part -> stroke count.
static func part_palette(picked: Array, parts_of: Dictionary, part_strokes: Dictionary, cap: int) -> Array[String]:
	var count := {}
	var pool: Array = parts_of.keys() if picked.is_empty() else with_parts(picked, parts_of, {})
	for ch: String in pool:
		for p: String in parts_of[ch]:
			count[p] = int(count.get(p, 0)) + 1
	var out: Array[String] = []
	for p: String in count:
		if part_strokes.has(p) and (not picked.is_empty() or int(count[p]) >= 2):
			out.append(p)
	if picked.is_empty() and out.size() > cap:
		out.sort_custom(func(x: String, y: String) -> bool:
			return int(count[x]) > int(count[y]) if count[x] != count[y] else x < y)
		out = out.slice(0, cap)
	out.sort_custom(func(x: String, y: String) -> bool:
		var a := int(part_strokes[x])
		var b := int(part_strokes[y])
		return a < b if a != b else x < y)
	return out
