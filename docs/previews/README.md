# Pending look-and-feel previews

Unfinished look-and-feel changes ship switched off, behind a launch setting that a player
has to turn on (product law 2). This page lists the previews that still use a launch
setting. Each retirement issue tracks the decision and the checks for removing that setting.

Each section names the launch setting, the issue that retires it, what the player sees
change, the frames that already exist for it, and what that issue says is still
unfinished. The frames are linked from the evidence folders that recorded them. Only the
two previews with no frames got new ones, in
[the #1457 evidence folder](../evidence/issue-1457-preview-judgement/README.md).

## How to decide

Each preview takes one of three answers:

- **Flip on**: the preview becomes what every player sees, and its launch setting is
  removed.
- **Iterate**: name the one gap to close first. The preview stays switched off until then.
- **Remove**: the preview and its launch setting are deleted. The shipped look stays as it
  is.

An answer is carried out through the retirement issue named in each section. A decision
date never turns a preview on by itself, and neither do green tests. Whichever answer is
given, saved characters must keep their shape and equipment.

## At a glance

| Preview | Launch setting | Retirement issue | Waiting since | Decision due |
|---|---|---|---|---|
| [Layered outfit pickers](#layered-outfit-pickers) | `WAR_LAYERED_OUTFIT_PICKERS` | [#336](https://github.com/devantler-tech/world-at-ruin/issues/336) | 2026-07-22 | — |
| [Walk cycle](#walk-cycle) | `WAR_WALK_CYCLE` | [#405](https://github.com/devantler-tech/world-at-ruin/issues/405) | 2026-07-27 | — |
| [Drifting ash](#drifting-ash) | `WAR_ASH_FIELD_DRIFT` | [#577](https://github.com/devantler-tech/world-at-ruin/issues/577) | 2026-07-29 | — |
| [Run cycle](#run-cycle) | `WAR_RUN_CYCLE` | [#868](https://github.com/devantler-tech/world-at-ruin/issues/868) | 2026-09-23 | — |
| [Regional exposed stone](#regional-exposed-stone) | `WAR_REGION_STONE` | [#1287](https://github.com/devantler-tech/world-at-ruin/issues/1287) | 2026-10-08 | 2026-11-07 |

"Waiting since" is the day the retirement issue was opened.

## Layered outfit pickers

**Launch setting:** `WAR_LAYERED_OUTFIT_PICKERS=1`. **Retires through:**
[#336](https://github.com/devantler-tech/world-at-ruin/issues/336).

**What the player sees change:** the character creator offers one row per body region and
layer, so clothing and armour can be chosen separately, including the head, feet and hand
armour pieces.

| Switch off | Switch on |
|---|---|
| ![Three outfit rows](../evidence/issue-1457-preview-judgement/layered-outfit-off.png) | ![Seven outfit rows with raw piece names](../evidence/issue-1457-preview-judgement/layered-outfit-on.png) |

[All frames and how they were taken](../evidence/issue-1457-preview-judgement/README.md#layered-outfit-pickers-war_layered_outfit_pickers-336)

**Still unfinished, from #336:**

> The reserved controls still use raw registry names and text-only rows.

> #227 delivers player-facing wardrobe labels and authored visual choices for every exposed layer control.

**Decide:** flip on · iterate (name the gap) · remove.

## Walk cycle

**Launch setting:** `WAR_WALK_CYCLE=1`. **Retires through:**
[#405](https://github.com/devantler-tech/world-at-ruin/issues/405).

**What the player sees change:** walking plays an authored stride with planted feet,
instead of the standing pose sliding across the ground.

![The walk at eight evenly spaced phases](../evidence/issue-904-planted-feet/walk-phases.png)

![The walk from the follow camera](../evidence/issue-904-planted-feet/follow-walk.png)

[Planted-feet evidence and measurements](../evidence/issue-904-planted-feet/README.md) ·
[how the gait is driven at speed](../evidence/issue-516-gait-drive/README.md)

**Still unfinished, from #405:**

> Foot contact remains credible on representative flat and uneven Reach terrain without visible sliding or penetration.

> Starting, stopping, turning, sprinting, leaving the ground, and landing transition without a hard pose snap; separately authored run/jump slices are linked where they own those states.

**Decide:** flip on · iterate (name the gap) · remove. #868 says the walk and run may be
retired together, provided each gait's evidence is recorded.

## Drifting ash

**Launch setting:** `WAR_ASH_FIELD_DRIFT=1`. **Retires through:**
[#577](https://github.com/devantler-tech/world-at-ruin/issues/577).

**What the player sees change:** the ash lying in each hollow moves and thins in patches
with the wind, instead of the whole pool swelling as one mass.

| Held still | After two seconds | After four seconds |
|---|---|---|
| ![Ash with the field clock held](../evidence/issue-328-ash-motion/ash-motion-control-1.png) | ![Ash field at two seconds](../evidence/issue-328-ash-motion/ash-motion-phase-04.png) | ![Ash field at four seconds](../evidence/issue-328-ash-motion/ash-motion-phase-08.png) |

[All eight phases, the controls and the measurements](../evidence/issue-328-ash-motion/README.md)

**Still unfinished, from #577:**

> The measured field motion is quoted against the maximum same-run control-pair floor and a maintainer accepts the result against the exact named moving and still references.

> The ash preserves readable terrain and silhouettes, no longer reads as one broad exposure shift, and shows no unacceptable froxel banding, temporal smearing, or supported-GPU performance regression.

**Decide:** flip on · iterate (name the gap) · remove.

## Run cycle

**Launch setting:** `WAR_RUN_CYCLE=1`. **Retires through:**
[#868](https://github.com/devantler-tech/world-at-ruin/issues/868).

**What the player sees change:** sprinting plays an authored run with planted feet,
instead of the upright standing pose sliding at sprint speed.

![The run at eight evenly spaced phases](../evidence/issue-904-planted-feet/run-phases.png)

![The run from the follow camera](../evidence/issue-904-planted-feet/follow-run.png)

[Planted-feet evidence and measurements](../evidence/issue-904-planted-feet/README.md) ·
[how the gait is driven at speed](../evidence/issue-516-gait-drive/README.md)

**Still unfinished, from #868:**

> At-speed sprinting has reviewed real-travel evidence from the shipped player path, not only fixed-phase frames (see #516).

> Walk↔run and run↔airborne transitions show no hard pose snap on the default path.

**Decide:** flip on · iterate (name the gap) · remove. If the run flips on before the walk,
the default path must still blend cleanly from the standing pose into the run.

## Regional exposed stone

**Launch setting:** `WAR_REGION_STONE=1`, which only works together with
`WAR_GROUND_PLATES=1`. **Retires through:**
[#1287](https://github.com/devantler-tech/world-at-ruin/issues/1287). **Decision due:**
2026-11-07.

**What the player sees change:** how much bare stone shows through the ground depends on
the region. Scoured Bonepale shows broad bare stone and the ash flats bury more of it,
instead of one amount everywhere.

| View | One amount everywhere | By region |
|---|---|---|
| Bonepale | ![Bonepale with the shared amount](../evidence/issue-550-regional-stone/bonepale-neutral.png) | ![Broader bare stone in Bonepale](../evidence/issue-550-regional-stone/bonepale-regional.png) |
| Cinderreach | ![Cinderreach with the shared amount](../evidence/issue-550-regional-stone/cinderreach-neutral.png) | ![Sparse bare stone in Cinderreach](../evidence/issue-550-regional-stone/cinderreach-regional.png) |

[Regional stone evidence and measurements](../evidence/issue-550-regional-stone/README.md)

**Still unfinished, from #1287:**

> Compare fixed walking and grazing captures in at least two decided region interiors and across blended boundaries. Judge wear, contact shadows, repeated polygon shapes and material separation against the art target, with the maintainer's taste decision recorded.

> Measure the actual full-on regional geometry and both ground shaders with the viewport GPU instrument on supported hardware; preserve the parent raised-stone activation budget in #548.

The GPU cost was measured on 2026-10-08 under Vulkan, within its budget; the default Metal
driver still reports no GPU timings, as recorded on #1287.

**Decide:** flip on · iterate (name the gap) · remove.
