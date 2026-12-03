---
name: testing
description: Writing, running and choosing tests for SpaDES modules, toolkit packages and R packages such as LandR: testthat layout, minimal fixtures, simInit()/spades() patterns, CI; what to test (scenarios, combinations, workflows, fault injection, before/after comparisons) and which findings to fix now. Use when adding, running or reviewing tests.
metadata:
  ecosystem: SpaDES, LandR
  version: "1.1"
---

# SpaDES / LandR testing

Tests use **testthat**. Do not create tests unless asked; when asked, follow the existing
conventions in the target module or package rather than imposing new ones.

## Two kinds of test

- **Unit tests** exercise one thing in isolation: a single helper function, a single
  event, or a single module's `init`.
- **Integration tests** exercise a **chain of modules** communicating through shared
  `simList` objects (one module's `createsOutput` feeds another's `expectsInput`).

## Module test layout

- `tests/testthat/setup.R` — shared setup for the suite (from the module template).
- `tests/testthat/test-<name>.R` — one file per function or event, named after the thing
  tested, e.g. `test-<helperFn>.R`, `test-<Module>Init.R`.

Read an existing test in the target module before writing a new one, to match its fixtures
and style. In LandR, `Biomass_core` is the richest reference (10 test files).

## Building minimal inputs

Tests construct small, deterministic objects in memory: tiny raster layers and
`data.table`s with a handful of rows/pixel groups. Prefer fixed values with known expected
outputs over random data. If randomness is unavoidable, set a seed (a random integer, not
a special value like 42), and keep the study area tiny so tests run fast and reproducibly.

## Unit test patterns

### (a) Testing a single module helper function

Initialize a minimal `simList` so the module's functions are available, then call the
function directly. An exported function is visible by name; otherwise reach it via
`sim$.mods$<Module>$<fn>`:

```r
test_that("<helperFn> computes the expected result", {
  library(SpaDES.core); library(data.table)
  mySim <- simInit(
    times   = list(start = 0, end = 1),
    params  = list(.globals = list(verbose = FALSE)),
    modules = list("<Module>"),
    objects = list(),
    paths   = list(modulePath = "..", outputPath = tempdir())
  )
  input <- data.table(id = 1L, x = 1:5)               # small, fixed fixture

  fn <- if (exists("<helperFn>")) `<helperFn>` else mySim$.mods$`<Module>`$`<helperFn>`
  out <- fn(input)

  expect_equal(out$y, c(2, 4, 6, 8, 10))              # replace with known values
})
```

### (b) Testing an event / module init

Run the module (or a couple of events) and assert on the resulting `simList`:

```r
test_that("<Module> init produces its output object", {
  mySim <- simInit(times = list(start = 0, end = 2), params = parameters,
                   modules = list("<Module>"), objects = objects,
                   paths = list(modulePath = "..", outputPath = tempdir()))
  out <- spades(mySim, debug = FALSE)
  expect_s4_class(out, "simList")
  expect_true(!is.null(out$<outputObject>))
})
```

## Integration tests (multi-module workflows)

Examples in LandR: `Biomass_*DataPrep -> Biomass_core`; `fireSense_*Fit -> fireSense_*Predict`.

```r
test_that("<upstream> -> <downstream> chain runs end to end", {
  mySim <- simInit(
    times   = list(start = 0, end = 2),
    params  = params,
    modules = list("<upstream>", "<downstream>"),
    objects = objects,
    paths   = list(modulePath = "..", outputPath = tempdir(), inputPath = tempdir())
  )
  out <- spades(mySim, debug = FALSE)
  expect_s4_class(out, "simList")
  # assert the handoff object exists and is well-formed
  expect_true(nrow(out$<handoffObject>) > 0)
})
```

Guidance:

- Keep the study area tiny (a few pixels) so the chain runs fast and deterministically.
- Use `reproducible::Cache()` and prebuilt fixtures for expensive data prep; cache to a
  `tempdir()` so tests stay hermetic.
- Assert on the **interface objects** passed between modules, plus a coarse end-state check.
- Stub downloads, or supply them via `objects`, to keep tests fast; but keep one real
  offline test of each download (see "Fault injection" below).
- Assert on what each module receives, not only the end state: the probe module below
  shows which module saw what, and when.

## What to test

The sections above say how to write a test. This says which cases to cover. It comes from
the review of SpaDES.core#551, where a reviewer's reprexes found bugs the package's own
tests did not. Each technique applies to one module, a toolkit change, or an R package
function.

1. **Scenario testing: the ways people will use it.** A module alone with every default
   (all of `.inputObjects` runs), with the user's own objects, and in a typical project. A
   toolkit change with a beginner's setup, an existing project that knows nothing of the
   change, and an advanced one. A package function with the calls modules actually make.
2. **Testing combinations: every way it can be called.** Each expected input supplied or
   left to `.inputObjects` (both sides of every `suppliedElsewhere()`); every route an
   object can arrive by (`objects`, `inputs`, `alreadyRun`, a module that creates it);
   parameters at 0, NA and extremes; `sf` and `SpatVector`; several polygons, another CRS.
   Check the **shape** of the result (class, features, columns), not only its size.
3. **Workflow testing: across a project's life.** Several years, not one; a cached rerun;
   outputs written to files and read back (attributes are lost); a data-preparation
   `simInit()` whose saved outputs feed a main `simInit()`.
4. **Fault injection: make failures happen.** Offline for real, with a fresh `inputPath`:
   `Sys.setenv(https_proxy = "http://127.0.0.1:9", HTTPS_PROXY = "http://127.0.0.1:9")`.
   Missing or empty files, a year with no fires, all-NA rasters, a suggested package not
   installed. If an error tells the user what to do, test that doing it works. If a new
   option inherits its default from an existing one, set the existing one alone.
5. **Differential testing: compare two versions.** Before and after a change with the same
   seed; cached and uncached; online and offline; old and new SpaDES.core or LandR; a
   proposed alternative against the current code, on a few real study areas.

### Which findings to fix now

We have no measure of how often a case occurs, so do not guess one. For each finding,
write down **what has to be true for it to happen** (e.g. "offline, *and* a module with a
country `spatialExtent`, *and* never downloaded before"), and **how wide the change is**.
Be honest about conditions that are not rare for us: HPC compute nodes are often offline,
and `inputs =` with no `objects` is ordinary. A change every module or project goes
through (`simInit()`, `setupProject()`, a widely used LandR function) deserves all five
techniques; a change inside one module, fewer.

- **Fix now** when the conditions are ordinary, or the change is wide and the fix cheap.
- **Note it** (in the PR, or an issue) when it needs several uncommon conditions at once.
  Do not let it hold up the work, and do not build machinery for it.

A finding is not more important because it comes with a reprex, and a wide change is not
wrong because careful testing finds corner cases.

### The probe module (SpaDES)

`scripts/probeModule.R` writes a module that records what it sees of chosen objects at
`.inputObjects` and `init`. Put probes before and after a module to see what it receives
and produces:

```r
## or source() it from GitHub: .../PredictiveEcology/AI/main/plugins/shared-conventions/skills/testing/scripts/probeModule.R
source("scripts/probeModule.R")
probeModule("probe", modulePath, objs = c("studyArea", "studyAreaReporting"))
probeRun(spades(simInit(times = list(start = 0, end = 1), modules = "probe",
                        objects = list(studyAreaReporting = sar),
                        paths = list(modulePath = modulePath))))
probeTable()
#>   module         stage studyArea studyAreaReporting
#> 1  probe .inputObjects      <NA>   2500 km2, 1 feat
#> 2  probe          init      <NA>   2500 km2, 1 feat
```

`params`, `outputs`, `io` and `init` let a probe stand in for a real module.

### Before replying to a reviewer

Run every factual claim in the reply. On SpaDES.core#550 a posted reply said a failure
"only happens near a border"; it happened anywhere, and the reviewer found it.

## Package tests

Toolkit packages (`SpaDES.core`, `SpaDES.tools`, `reproducible`, `Require`, etc.) and LandR
accessory packages (`LandR`, `LandR.CS`, `fireSenseUtils`) all use the standard testthat
package layout (`tests/testthat/` + `tests/testthat.R`). Run them via the devtools workflow
— see `spades-package-development` (toolkit) — e.g. `devtools::test("<Package>")`.
`fireSenseUtils/tests/testthat/test-data.R` is an existing LandR example; `LandR` has no
suite yet.

## Running tests

- Module: CI (`testthat-module.yaml`, calling the shared
  `PredictiveEcology/actions/.github/workflows/testthat-module.yaml@main`) converts the
  module to a package with `SpaDES.core::convertToPackage()` and runs
  `testthat::test_local()` on it. Run it the same way locally when tests call
  module-internal functions; `testthat::test_file()` on a single file works for
  self-contained tests.
- Package: `devtools::test("<Package>")`.
- Always run from a context where the module's `reqdPkgs` (or the package's dependencies)
  are installed; use `Require()` to load them.

<!--Note to Ceres: request input from Eliot and Alex.-->
