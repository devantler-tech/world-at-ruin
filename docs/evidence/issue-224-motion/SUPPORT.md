# How still a loaded foot stays

Run `godot --headless --path client res://tests/gait_support_test.tscn`. The
scene builds each character through the game's own player and samples the
skeleton at 240 Hz for four seconds, on level ground and up and down a 15%
grade.

A foot counts as loaded while its lower sole marker is within 1 mm of the
floor. The heel and the forefoot share one footprint, so the ankle may roll
over a still contact. A foot that sinks more than 1 mm fails.

| Speed (m/s) | Steps/s | Left / right contact (ms) | Both down (ms) | Both airborne (ms) | Hip travel (mm) | Most drift, side / forward (mm) |
| --- | --- | --- | --- | --- | --- | --- |
| 1.6 | 2.254 | 517 / 521 | 75 | 0 | 60 | 0.001 / 0.002 |
| 6.0 | 2.927 | 133 / 133 | 0 | 208 | 94 | 0.001 / 0.004 |
| 10.5 | 4.286 | 79 / 79 | 0 | 154 | 94 | 0.001 / 0.008 |

The Elder takes shorter steps: 2.353, 3.000 and 4.364 per second. The limits
are 0.5 mm of drift per axis, 8 ms per interval and 0.04 steps per second. The
old motion fails every case.

On the two grades the largest drift was 0.023 mm to the side and 0.008 mm
forward. This measures the posed shoe, not the soft cloth around it. A
separate scene covers raised stone.
