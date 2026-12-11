# Run timing measurements — 2026-11-17

Existing ARBrush project; `/tmp/ARBrushBuild` reused throughout. No Clean, no fresh cache directory, no new dependency. Single measurements, not statistical benchmarks. Builds/tests ran sequentially to avoid deliberately competing for CPU.

| Stage | Wall time (s) | Detail |
|---|---:|---|
| Focused geometry test executable compile | 11.271 | `/tmp/ARBrush-fill-grid-test-compile.log` |
| Focused test execution | 0.244 | `/tmp/ARBrush-fill-grid-test-run.log` |
| First Debug build this iteration (cached modules, not cold) | 13.051 | `/tmp/ARBrush-fill-grid-debug-baseline.log` |
| Debug after one actual UI caption/catalog edit | 6.145 | `/tmp/ARBrush-fill-grid-debug-ui.log` |
| Debug no source change (diagnostic probe only) | 1.517 | `/tmp/ARBrush-fill-grid-debug-noop.log` |
| Release delivery build | 21.934 | `/tmp/ARBrush-fill-grid-release-final.log` |
| Device in-place installation | 1.331 | `/tmp/ARBrush-fill-grid-install.log` |

Build Timing Summary task totals (parallel task sums; **do not add them to wall time**):

| Build | SwiftCompile task sum / count | Emit module | Link | CodeSign |
|---|---|---|---|---|
| debug-baseline | 34.253 s / 12 | 0.908 s / 1 | 0.321 s / 3 | 0.178 s / 3 |
| debug-ui-incremental | 3.721 s / 1 | 0.488 s / 1 | 0.294 s / 2 | 0.159 s / 3 |
| debug-no-change | not run | not run | not run | not run |
| release-delivery | 19.268 s / 1 | not run | 0.255 s / 1 | 0.067 s / 1 |

## Launch and AR phases

| Event | Host-observed seconds after launch command | Device log evidence |
|---|---:|---|
| process-launched | 0.292 | `Launched application with com.ruoyu50.ARBrush bundle identifier.` |
| first-scene-update | 1.160 | `[ARBrush.Drawing] RUN first scene update after Brush init=0.253807916684309s` |
| first-camera-frame | 2.033 | `[ARBrush.Drawing] RUN first camera frame after Brush init=1.1536222500144504s, age=0.0405909170222003s` |
| first-normal-pose | 2.515 | `[ARBrush.Drawing] RUN first normal AR pose after Brush init=1.6352291666844394s` |

Host timings include device bridge/console delivery. Device elapsed numbers use the Brush-instance clock, which starts after earlier property initialization (including ARView allocation); they are **not full process-start timings**. The first scene update is not a GPU-present/instruments first-visible-frame measurement. Camera frame and fresh normal AR pose are separate milestones. No physical gesture usability inferred from a normal pose.

## Findings and daily workflow

- Release uses `SWIFT_COMPILATION_MODE = wholemodule`. A small UI edit still compiles the25-file Swift module in one task; this delivery compile dominated wall time. No C++ source/library added.
- Debug uses incremental Swift compilation. Its actual caption edit compiled **only ContentView.swift**, plus module/link/sign/resource steps. Debug baseline had12 compile tasks using existing cache; it was not a clean benchmark. No settings were changed solely to advertise an optimization.
- No-op Debug performed no SwiftCompile/Ld/CodeSign task. This was an explicit measurement probe, **not the daily Run workflow**. If the source/executable manifest and installed version match, skip build and install and launch the installed app directly.
- Tests are not attached to an Xcode test target/shell build phase in this project. Previous broad pure-suite runs were agent-invoked commands, not unavoidable Run work. This turn compiled one focused harness for changed grid/extrusion/Fill behavior; it was rerun after adding concave cases. No all-nine-suite rerun for the caption edit. Earlier per-suite times were not measured and are not reconstructed here.
- Recommend Debug for ordinary input/UI diagnosis, retaining this stable DerivedData and Release for performance/delivery validation. Do not promise every Debug run matches this sample.
- Signature verification passed. Installation/launch were successful; no locked-device/signature-error rebuild loop occurred. When those fail, inspect the exact device error before doing anything to source/build cache.
- Manifold not adopted. First/incremental dependency build, C++ compilation and backend-link overhead are N/A; no hidden per-drag build step.

Raw records: `/tmp/ARBrush-fill-grid-timings.json`; live console: `/tmp/ARBrush-fill-grid-console.log`. Later user movement may add events; update actual acceptance separately.
