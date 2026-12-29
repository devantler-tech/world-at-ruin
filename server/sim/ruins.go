package sim

import (
	"fmt"
	"slices"
)

// Footprint is a strictly convex, counterclockwise ring of XZ pairs in mm.
// Closing the ring is implicit. Holes and gaps require separate solid pieces.
type Footprint [][2]int64

const (
	ruinCellMM     = 4_000
	maxRuinCount   = 4096
	maxRuinSpanMM  = 16_000
	maxRuinCorners = 64
)

type ruinShape struct {
	points Footprint
	lo, hi [2]int64
}

// Ruins is a static spatial index. Buckets are populated once, in file order.
// The same immutable index may be shared by multiple worlds.
type Ruins struct {
	shapes []ruinShape
	cells  map[cellKey][]int
}

// NewRuins validates the complete layout before a world can opt in. Bounded
// footprints cap each insertion at 25 grid cells. They also keep even the
// longest edge's squared length times maxRadiusMM² at most 5.12e18.
func NewRuins(footprints []Footprint) (*Ruins, error) {
	if len(footprints) == 0 || len(footprints) > maxRuinCount {
		return nil, fmt.Errorf("sim: invalid ruin count %d", len(footprints))
	}
	r := &Ruins{cells: make(map[cellKey][]int)}
	for i, points := range footprints {
		if len(points) < 3 || len(points) > maxRuinCorners {
			return nil, fmt.Errorf("sim: invalid corner count at ruin %d", i)
		}
		s := ruinShape{points: slices.Clone(points), lo: points[0], hi: points[0]}
		for _, v := range points {
			for k, n := range v {
				s.lo[k], s.hi[k] = min(s.lo[k], n), max(s.hi[k], n)
				if n < -maxWorldExtentMM || n > maxWorldExtentMM || s.hi[k]-s.lo[k] > maxRuinSpanMM {
					return nil, fmt.Errorf("sim: invalid extent at ruin %d", i)
				}
			}
		}
		// Local turns alone can admit self-intersecting stars.
		for j, a := range points {
			next := (j + 1) % len(points)
			b := points[next]
			for k, v := range points {
				if k != j && k != next && (b[0]-a[0])*(v[1]-a[1]) <= (b[1]-a[1])*(v[0]-a[0]) {
					return nil, fmt.Errorf("sim: invalid convex ring at ruin %d", i)
				}
			}
		}
		r.shapes = append(r.shapes, s)
		for x := floorDiv(s.lo[0], ruinCellMM); x <= floorDiv(s.hi[0], ruinCellMM); x++ {
			for z := floorDiv(s.lo[1], ruinCellMM); z <= floorDiv(s.hi[1], ruinCellMM); z++ {
				key := cellKey{x, z}
				r.cells[key] = append(r.cells[key], i)
			}
		}
	}
	return r, nil
}

func ceilRoot(n int64) int64 {
	v := isqrt(n)
	if v*v < n {
		v++
	}
	return v
}

// span intersects an axis line at transverse coordinate p with this solid
// expanded by a capsule radius. Return the open interval of forbidden integer
// centres, rounding both contacts outwards. Tangency is legal. The boundary
// consists of the parallel offset edges and circular arcs at the vertices.
// Swapping the two axes reverses winding, hence the sign change for Z.
func (s *ruinShape) span(axis int, p, radius int64) (int64, int64) {
	other, sign := 1-axis, int64(1)
	if axis == 1 {
		sign = -1
	}
	lo, hi := int64(2*maxWorldExtentMM), int64(-2*maxWorldExtentMM)
	rr := radius * radius
	a := s.points[len(s.points)-1]
	for _, b := range s.points {
		offset := p - a[other]
		if d := rr - offset*offset; d > 0 {
			reach := ceilRoot(d)
			lo, hi = min(lo, a[axis]-reach), max(hi, a[axis]+reach)
		}

		// At an offset edge the transverse endpoints shift by -m/|edge|.
		// Compute floor and ceiling exactly to test the finite segment.
		dx, dz := b[axis]-a[axis], b[other]-a[other]
		if dz != 0 {
			l2 := dx*dx + dz*dz
			m := sign * dx * radius
			f := isqrt(m * m / l2)
			c := f
			if f*f*l2 < m*m {
				c++
			}
			if m < 0 {
				f, c = -c, -f
			}
			if p >= min(a[other], b[other])-f && p <= max(a[other], b[other])-c {
				// Signed distance along the scan axis, rounded toward the exterior.
				num := sign*dx*offset + ceilRoot(l2*rr)
				d := -floorDiv(-num, max(dz, -dz))
				if sign*dz > 0 {
					hi = max(hi, a[axis]+d)
				} else {
					lo = min(lo, a[axis]-d)
				}
			}
		}
		a = b
	}
	return lo, hi
}

// axis sweeps from start to target with the other axis fixed at p. All
// candidates see this same segment. Min/max reductions make the result
// independent of repeat visits to a shape spanning multiple cells.
func (r *Ruins) axis(axis int, start, target, p, radius int64) (stop, low, high int64) {
	stop, low, high = target, start, start
	left, right := min(start, target)-radius, max(start, target)+radius
	other := 1 - axis
	visit := func(i int) {
		s := &r.shapes[i]
		if s.lo[axis] >= right || s.hi[axis] <= left || s.lo[other] >= p+radius || s.hi[other] <= p-radius {
			return
		}
		lo, hi := s.span(axis, p, radius)
		switch {
		case start <= lo:
			stop = min(stop, lo)
		case start >= hi:
			stop = max(stop, hi)
		default:
			low, high = min(low, lo), max(high, hi)
		}
	}
	x0, x1 := floorDiv(left, ruinCellMM), floorDiv(right, ruinCellMM)
	z0, z1 := floorDiv(p-radius, ruinCellMM), floorDiv(p+radius, ruinCellMM)
	if axis == 1 {
		x0, x1, z0, z1 = z0, z1, x0, x1
	}
	// A world-spanning speed or huge test capsule must not turn a short
	// list of footprints into hundreds of thousands of empty bucket reads.
	if (x1-x0+1)*(z1-z0+1) > 64 {
		for i := range r.shapes {
			visit(i)
		}
		return stop, low, high
	}
	for x := x0; x <= x1; x++ {
		for z := z0; z <= z1; z++ {
			for _, i := range r.cells[cellKey{x, z}] {
				visit(i)
			}
		}
	}
	return stop, low, high
}

// eject is only for a spawn or correction inside stone. Search the four
// cardinal rays for the nearest free centre in bounds. Every hop exits at
// least one convex polygon for good. Ties prefer -X, +X, -Z, +Z in order.
func (r *Ruins) eject(pos Vec3, radius int64, bounds Bounds) Vec3 {
	best, distance := pos, int64(2*maxWorldExtentMM+1)
	for axis := range 2 {
		start, p, lower, upper := pos.X, pos.Z, bounds.Min.X, bounds.Max.X
		if axis == 1 {
			start, p, lower, upper = pos.Z, pos.X, bounds.Min.Z, bounds.Max.Z
		}
		for dir := int64(-1); dir <= 1; dir += 2 {
			at := start
			for at >= lower && at <= upper && dir*(at-start) < distance {
				_, lo, hi := r.axis(axis, at, at, p, radius)
				if lo == hi {
					distance = dir * (at - start)
					best = pos
					if axis == 0 {
						best.X = at
					} else {
						best.Z = at
					}
					break
				}
				at = lo
				if dir > 0 {
					at = hi
				}
			}
		}
	}
	return best
}

// constrain is shared by intent integration and separation pushes. Resolve
// X then Z against the full swept intervals so a blocked movement can slide
// and even a single very fast tick cannot skip a thin wall.
func (w *World) constrain(from, target Vec3, radius int64) Vec3 {
	target = w.bounds.clamp(target)
	if w.Ruins == nil || radius <= 0 {
		return target
	}
	x, lo, hi := w.Ruins.axis(0, from.X, target.X, from.Z, radius)
	if lo != hi {
		return w.Ruins.eject(from, radius, w.bounds)
	}
	target.X = x
	target.Z, _, _ = w.Ruins.axis(1, from.Z, target.Z, x, radius)
	return target
}
