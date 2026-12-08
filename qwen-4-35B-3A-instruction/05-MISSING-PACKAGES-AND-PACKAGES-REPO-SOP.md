# 05 — Missing Packages SOP: Build in Project Root AND Publish to `packages/` Repo

> **Core User Requirement:** Whenever the source repo depends on a third-party library that is NOT in Cluster `std/` AND NOT yet in `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/`, you MUST build a complete, working pure-Cluster package in **BOTH places**:
> 1. **Inside the target project's root** (so the converted project compiles self-contained offline)
> 2. **Inside `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/`** (so the entire Cluster ecosystem gains the package permanently!)

---

## Step 1 — Detect & Verify Missing Packages

Run:
```sh
cluster-anything modules scan <SOURCE_REPO> --json
```
Check each dependency classification:
- `Std` -> already in `/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/std/` -> map directly (`import "std/..."`).
- `Package` -> already exists in `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/` -> verify its `.cl` code compiles with `cl check`, then wire it in!
- `Missing` -> **NOT YET IN CLUSTER!** Execute Steps 2–5 below for EVERY genuinely required `Missing` library.

*(Note: Ignore language stdlibs like `std`, `core`, `alloc`, `crate`, `self`, `super`, internal relative modules, or doc prose; focus on actual third-party libraries and domain packages.)*

---

## Step 2 — Choose One of Two Clean Dual-Location Layouts

Look at how existing `cluster-lang-org` repos do this:

### Pattern A — Standalone Library Package (when converting a library dependency like `toml`, `base64`, `semver`, `bpe`, `qr`, `png`)
1. Create the full package inside the ecosystem `packages` repo:
   `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg_slug>/`
   with this exact structure (matching `cl-module-vol-111` convention):
   ```
   cl-<pkg_slug>/
     cl.toml
     package.zk
     README.md
     src/<mod_ident>.cl       # Real pure Cluster implementation (zero stubs!)
     tests/test_<mod_ident>.cl
   ```
2. **AND wire a copy / symlink into the target project root**:
   `<TARGET_PROJECT>/packages/cl-<pkg_slug>/` or `<TARGET_PROJECT>/src/vendor/<mod_ident>.cl`
   AND declare it in `<TARGET_PROJECT>/cl.toml`:
   ```toml
   [dependencies]
   <mod_ident> = "packages/cl-<pkg_slug>"
   ```

### Pattern B — Full Application + Reusable Library (`minimind`, `forma`, `git`, `cl-megabatch`)
When the converted repo itself IS a reusable engine:
1. Build the full repository at:
   `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/<repo_name>/`
   containing BOTH `src/main.cl` (`entry`) AND `src/<repo_name>.cl` (`lib` barrel re-exporting public modules!).
2. Register the package in the `packages` repo via symlink:
   ```sh
   ln -sfn /media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/<repo_name> \
     /media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<repo_name>
   ```
   *(If you build a standalone helper library in `<TARGET_PROJECT>/packages/<pkg>/`, ALSO mirror/copy that standalone package into `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg>/`!)*

---

## Step 3 — Exact Package Manifest Templates

### `cl.toml`
```toml
[package]
name = "cl-<pkg_slug>"
version = "0.1.0"
edition = "2026"
entry = "src/<mod_ident>.cl"
domain = "general-ecosystem"
license = "MIT"
```
*(Set `license` to match upstream — e.g. `"GPL-3.0-or-later"` if porting GPL code, `"MIT"` or `"Apache-2.0"` otherwise.)*

### `package.zk`
```cl
// cl-<pkg_slug> Package Manifest
name := "cl-<pkg_slug>"
version := "0.1.0"
description := "Pure Cluster implementation of <upstream_name>"
main := "src/<mod_ident>.cl"
license := "MIT"
author := "cluster-anything <cluster-lang@users.noreply.github.com>"
```

### `README.md`
Document:
- What upstream library it implements
- Exact exported `model`, `enum`, and `fn` signatures
- Build/test command (`cl check src/<mod_ident>.cl`, `cl build tests/test_<mod_ident>.cl`)
- Usage snippet (`import "cl-<pkg_slug>"` / `import "../packages/cl-<pkg_slug>/src/<mod_ident>"`)

---

## Step 4 — Hard Quality Rules for Missing Packages (NO EMPTY WRAPPERS!)

When `cluster-anything modules ensure` runs offline/synthetically, it may generate minimal scaffolding. **Qwen MUST NEVER leave synthetic scaffolding in place.** Every new package you write MUST:
1. Prefix all public functions consistently (e.g. `toml_parse`, `semver_cmp`, `img_decode_png`) to prevent symbol collisions when consumers import multiple packages together.
2. Implement the **real algorithm / parser / codec / math** covering every symbol and edge case used by the target repo.
3. Have a strict DAG import structure (`src/<mod_ident>.cl` imports only `std/*` or lower-level packages, never circular!).
4. Avoid `02-COMPILER-TRAPS-AND-GOTCHAS.md` errors completely (`&vec` mutations via `.push()`/`[(i)]`, no slice `==` string, no `mem_free`).

---

## Step 5 — Mandatory Dual Verification Check

Before linking a new package into the target project, verify ALL THREE checks pass:
```sh
# 1. Package itself checks cleanly
cl check /media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg_slug>/src/<mod_ident>.cl

# 2. Package unit test suite compiles and passes
cl build /media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg_slug>/tests/test_<mod_ident>.cl -o /tmp/test_pkg.out && /tmp/test_pkg.out

# 3. Target project imports and compiles with the package
cd <TARGET_PROJECT> && cl check src/main.cl && cl build src/main.cl -O2 -o bin/<app>
```
Remember to test importing your package **alongside other packages** so there are zero duplicate helper names!
