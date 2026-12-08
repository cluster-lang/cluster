# 04 — End-to-End Conversion Workflow (`cluster-anything` + IR Lift + Wave Build)

> Follow this exact step-by-step workflow when converting ANY foreign codebase (`Python`, `Rust`, `C`, `C++`, `Go`, `Java`, `TS/JS`, `C#`, `PHP`, `Ruby`, `PowerShell`) into a **100% complete pure-Cluster project**.

---

## 1. Phase 0: Pre-Flight Recon (NEVER Skip!)

1. Run dependency & architecture analysis BEFORE writing `.cl` files:
   ```sh
   cluster-anything doctor
   cluster-anything analyze <SOURCE_REPO>
   cluster-anything modules scan <SOURCE_REPO> --json
   ```
2. Generate the topological migration plan via `cluster-anything convert --dry-run`:
   ```sh
   mkdir -p <TARGET_DIR>/.ir_migration
   cluster-anything convert <SOURCE_REPO> \
     --out <TARGET_DIR> \
     --ir-mode hybrid \
     --llm-mode offline \
     --dry-run --json > <TARGET_DIR>/.ir_migration/MIGRATION_PLAN.json
   ```
   *(If driving Qwen via `cluster-anything`'s OpenAI-compatible AI runner, set:
   `CLUSTER_ANYTHING_LLM_MODE=local`, `CLUSTER_ANYTHING_LLM_URL=http://127.0.0.1:<PORT>/v1/chat/completions`, `CLUSTER_ANYTHING_MODEL=qwen4-35b-a3b` and pass `--llm-mode local`.)*
3. Inspect ALL source files, CLI flags, subcommands, binary file formats, schemas, network protocols, and algorithms in `<SOURCE_REPO>` so you have a **100% Feature Inventory Matrix** before touching `src/`.

---

## 2. Phase 1: How `cluster-anything` Works (CIR vs LLVM IR Lift vs Native Cluster)

`cluster-anything` supports `--ir-mode <hybrid|cir|llvm>`:

1. **Shared Canonical Migration IR (`cir`)**:
   - Scans source ASTs (`RepoUsageProfile`), maps types (`int`, `float`, `string`, `vector[T]`, `dict[K, V]`), structs (`model`), `enum`s, and orders modules in bottom-up dependency waves, emitting `.cl` via `emit_cl.rs`.
2. **True Compiler LLVM IR Lift (`llvm` -> `cl-il lift`)** *(for self-contained C/C++/Rust algorithmic units)*:
   - Compiles standalone numeric/codec/crypto/routing modules cleanly to `.ll` and decompiles LLVM SSA -> structured `.cl` (`varint.c` -> `varint.cl`, `levenshtein.c` -> `levenshtein.cl`, `sha256.c` -> `sha256.cl`), verified by `cl check`.
   - **CRITICAL RAM & FILE-SIZE GUARD:**
     - **NEVER run `cargo rustc -- --emit=llvm-ir` with debuginfo on a multi-crate Rust workspace!** Unoptimized Rust debug `.ll` files easily exceed `150+ MB` and choke PC RAM.
     - Always emit IR on **single self-contained files** with `-O1` and `-C debuginfo=0` (and keep `.ll` files `< 4 MB`).
     - If a file heavily depends on `<unistd.h>`, `mmap`, `FILE*`, `OpenSSL`, C global jump tables (`@sane_ctype`), `core::fmt`, or external Cargo/pip ecosystems, **do NOT force raw IR lifting on it** — write clean idiomatic `.cl` backed by `std/` + missing ecosystem packages!
   - **Lifted C IR Runtime Rule:** In lifted `.cl` files (`src/ir/*.cl`):
     - Patch `fn free(p: ptr): return` so it does NOT call `mem_free(p)`.
     - Verify `i32` array stores use `ptr_write_i32` rather than `ptr_write`.
     - Verify unit tests pass at BOTH `-O0` and `-O3`.

---

## 3. Phase 2: Bottom-Up Wave Execution (Strictly Ordered)

NEVER dump 30 files at once and hope `cl check` passes! Build and verify **wave by wave** from leaves to entrypoints:

| Wave | Responsibility | Verify Before Moving On |
|---|---|---|
| **Wave 0** | Missing external packages (`05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md`) | Each package passes `cl check` & its own `tests/test_<pkg>.cl` |
| **Wave 1** | Core types, configs, error enums, binary byte buffers (`strbuf`), math (`Vec3`, tensors, PRNG) | Zero circular imports; leaf helpers tested |
| **Wave 2** | Pure-`.cl` / `cl-il`-lifted codecs, tokenizers, parsers, compressors, hashers, IR kernels | Exact byte/hash/numerical parity vectors match original |
| **Wave 3** | Domain engine (e.g., object store, CSG mesh booleans, autograd/backprop, query planner) | Domain unit assertions & invariants pass (`wt=1`, loss drops) |
| **Wave 4** | Application layers: DSL/script evaluator, CLI subcommands & flags, HTTP/MCP/stdio servers | Every single upstream subcommand + flag parsed in `src/main.cl` |
| **Wave 5** | Full `tests/test_<app>.cl` + differential tests against original repo binaries | Differential output match + zero stubs grep |

---

## 4. Phase 3: Rules for Zero-Shortcut Full Replication

When upstream has **N** subcommands, **K** file formats, or **M** algorithms:
1. Build an explicit checklist in `<TARGET_DIR>/.ir_migration/FEATURE_PARITY.md` listing **every single upstream function, CLI subcommand, flag, and file format**.
2. Track every item as `[x] Verified`, never silently drop an edge case.
3. If an upstream feature genuinely cannot run identically in standalone native Linux (e.g., proprietary NVIDIA CUDA kernels, browser WASM binary packaging, external Blender `.blend` RPC), isolate that boundary explicitly in `CONVERT_REPORT.md` — **never pretend a missing feature works**.
4. For **everything expressible in pure CPU algorithms, parsers, codecs, data structures, CLI, HTTP/MCP networking, and file I/O**, write 100% genuine `.cl` logic with zero shortcuts!
