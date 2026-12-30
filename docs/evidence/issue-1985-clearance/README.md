# Back and calf clearance, issue #1985

[Left before, right after](clearance.jpg). The shoulder of the Wanderer's
shirt was being replaced with long triangles across a moving seam. The
Brute's lower trouser leg was already too close at full detail. Keeping
the rear seam in the reduction and easing the cloth around the shin
addresses the two faults separately. This preserves the separate upper
thigh coverage from #2075. We change only the clothes.

## Repeating the comparison

Use Godot 4.8 Compatibility, virtual Xorg and llvmpipe at 800 × 450.
Load the starting recipes in Player, freeze the breath at one second and
use a warm key and cool rim. Compare the standing poses from behind
at 4.8 m. Aim at 1.275 m above ground for the shoulders and 0.285 m
for the calves. Use an 8° vertical field to inspect the standard 70°
shot. For the upper view multiply the error threshold by tan(35°)
divided by tan(4°) to hold the distant cut. The lower view keeps full
detail. Take a 450 square central crop. Check the same view running.

Run `./tools/run-client-test.sh garment_fit_test`. The test casts rays out
from the actual posed skin through the triangles sent for each distance.
Check both poses on the Wanderer, Brute and three additional builds. The
previous version misses both regions. In the revised cuts 864 near rays
and 2,112 distance rays all hit cloth.

## Reference, gap and originality

The [project clothing study](../issue-1985-cloth/README.md) compares the
[Guild Wars 2 creator](https://wiki.guildwars2.com/images/7/7d/Sylvari_Character_Creation.jpg)
with our work clothes. The cue is a continuous worn surface through a turn.
We chose the rear shoulder arch, a taper from the neckline and a local
allowance around the calf axis. Only the original kit, bone weights and
Godot simplification supplied geometry. No reference costume panels,
artwork or source data were used. Common tailoring is the main similarity
risk. These probes cover the upper back and calves in the enlarged
view. Stacked extreme controls can still break the waistline.
