extends Node
## What the frozen factory needs from the idle it was written with: a node to
## name and the length of a breath to spread the phases over. A reference is
## built, read and freed without entering the tree, and the idle only ever wrote
## poses, which no fingerprint reads. So the motion itself is left out.

const BREATH_PERIOD := 4.3

var phase_offset := 0.0
