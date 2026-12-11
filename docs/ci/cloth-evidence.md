# Cloth capture evidence

The required **Frame capture (cloth evidence)** job runs the baked comparison and
woven default on one native macOS worker. Visual changes select cloth and source
capture. Exported capture uses the narrower `export_affecting` selector. Changes
to the capture script or macOS installer also select cloth capture. The
**CI - Required Checks** aggregate requires a successful result when capture is
selected.

Each mode has a 15-minute limit. The second runs after a failed first mode
unless the workflow was cancelled. The worker has 32 minutes for both modes.

## What must stay complete

`tools/capture-cloth-evidence.sh` runs the windowed Metal scene with baked and
woven materials. Each mode captures front, rear, profile and gameplay views
with ten comparisons, including the original geometry and unrefined drape.
Both modes produce **80 PNGs and 80 caption files** in total. The helper runs
both modes without arguments, or accepts `off` for baked and `on` for woven.
CI invokes the helper once per mode. Each invocation requires all 40 images and
40 captions and refuses unknown, empty or extra arguments.

Each mode directory must be absent before capture. Atomic creation refuses reused
directories, files and symlinks before starting the engine, preserving the previous
capture instead of deleting it. Choose a fresh `RUNNER_TEMP` for another local run.
The stable client proof gate requires a successful capture result when visual
capture is selected; it accepts a skipped result only when capture was explicitly
not selected. This check is independent of the shared aggregate's skip policy.

Every mode must also emit its exact capture, refinement and boot verdicts.
Engine failures and script, shader or rendering errors fail the job even if a
pass marker appeared earlier. The existing recovered Metal fence-message filter
is unchanged. Each mode keeps separate temporary save, vault and recovery paths.
The job does not use a headless renderer as a substitute for rendered evidence.

The checkout uses the tested integration revision, full history and no persisted
credentials. `tools/install-ci-macos-godot.sh` downloads the workflow-pinned
engine, verifies its pinned SHA-512 before extraction, then installs its wrapper.
A headless editor import prepares the class-name cache before windowed capture.

Each artifact is `cloth-frames-<mode>-<tested integration SHA>`, containing its
40 images, 40 captions and mode log. Review both mode artifacts with the
source-frame artifact.
Other source-frame artifacts retain their non-cloth scenarios; exported-frame
evidence is unchanged.

## Validate a change

Run `bash tools/native-worker-plan.test.sh` for complete four-worker routing and
failure acknowledgements. Run `bash tools/cloth-capture.test.sh` for the actual capture script's synthetic
complete-set and refusal controls, the installer's checksum-before-install
controls, real Git change-routing fixtures and parsed required-job wiring.
Run `bash tools/client-proof-workflow-guard.test.sh` for the complete aggregate's
omission, skip and error-masking controls. These local tests validate enforcement;
they are not proof that real Metal rendered correctly.

Before promotion, inspect the complete hosted run at the proposed head: all
cloth modes must succeed, their two artifacts must contain all 160 images and captions, and
all other required jobs must remain green. Record source-frame, cloth and overall
feedback times, including setup and runner waits. Keeping every mode's 15-minute
bound is not proof that the entire workflow meets the portfolio's
15-minute feedback objective; remaining critical paths stay tracked separately.
