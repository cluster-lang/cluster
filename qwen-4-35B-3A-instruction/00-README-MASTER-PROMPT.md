# Qwen-4-35B-A3B Master Engineering Pack: Pure Cluster & Full-Replica Conversion

> **Target Folder:** `/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/qwen-4-35B-3A-instruction`  
> **Audience:** `Qwen 4 35B-A3B` (and coding agents converting large Python, Rust, C, C++, Go, Java, or JS/TS repositories into **100% pure, zero-shortcut Cluster `.cl` software + ecosystem packages**).

---

## 0. The Golden Law (Non-Negotiable)

1. **NO SHORTCUTS, NO STUBS, NO PLACEHOLDERS.** Every feature, subcommand, algorithm, binary encoder/decoder, parser, and flag present in the upstream source repository MUST be genuinely implemented in pure Cluster (`.cl`). Never emit `// TODO`, `stub()`, `unimplemented`, or hardcoded dummy return values.
2. **TRUE COMPLETE REPLICA.** Do not shell out to Python, Node, PyTorch, Blender, or system binaries (`python3`, `git`, `curl`, etc.) to fake functionality. Compile natively via `cl build` into pure Cluster native ELF binaries.
3. **USE CLUSTER STDLIB FIRST.** Never reimplement `fmath`, SHA-1/SHA-256, `zlib`, `json`, `http`, `net`, `fs`, `linalg`, or `tensor` when `std/` already provides a verified `.cl` module.
4. **MISSING PACKAGE = DUAL BUILD (ROOT + PACKAGES REPO).** Whenever the source repo uses a dependency not present in `std/` or `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/`, you MUST implement the complete package cleanly in **both**:
   - Inside the converted project root (`src/vendor/<pkg>/` or `packages/<pkg>/` + `cl.toml` wiring)
   - Inside `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg>/` (with its own `cl.toml`, `package.zk`, `README.md`, `src/`, and standalone passing `tests/`).
5. **VERIFY EVERY MODULE AFTER WRITING.** A file is NOT finished until `cl check <file>`, `cl build src/main.cl -O2 -o bin/<app>`, `tests/test_*.cl`, and upstream differential parity checks all pass with exit code `0`.

---

## 1. Instruction File Index (Read in Exact Order)

| File | Purpose | When Qwen Must Read It |
|---|---|---|
| [00-README-MASTER-PROMPT.md](00-README-MASTER-PROMPT.md) | System laws, ecosystem paths, ready-to-paste Qwen system prompt | Always read first at session start |
| [01-CLUSTER-LANGUAGE-BIBLE.md](01-CLUSTER-LANGUAGE-BIBLE.md) | Complete pure `.cl` syntax, types, models, enums, ownership, builtins, I/O | Before writing ANY `.cl` code |
| [02-COMPILER-TRAPS-AND-GOTCHAS.md](02-COMPILER-TRAPS-AND-GOTCHAS.md) | Real `zkc2` / `cl-il` compiler & runtime traps (saves 90% debug failures) | Before writing ANY `.cl` code and whenever debugging `cl check`/segfaults |
| [03-STDLIB-EXACT-API-GUIDE.md](03-STDLIB-EXACT-API-GUIDE.md) | Verified `std/` modules, exact function signatures, and foreign-to-`std/` map | When mapping imports & stdlib calls |
| [04-CLUSTER-ANYTHING-CONVERSION-WORKFLOW.md](04-CLUSTER-ANYTHING-CONVERSION-WORKFLOW.md) | `cluster-anything` CLI + Wave-by-Wave + LLVM IR lift SOP + RAM safety | At the start of any repository migration |
| [05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md](05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md) | Step-by-step protocol to create & publish missing packages to root + `packages/` | Whenever `modules scan` shows missing libraries |
| [06-LANGUAGE-BY-LANGUAGE-TRANSLATION-RULES.md](06-LANGUAGE-BY-LANGUAGE-TRANSLATION-RULES.md) | Exact Python / Rust / C / C++ / Go / Java -> Cluster translation patterns | While translating domain modules wave by wave |
| [07-TESTING-PARITY-BENCHMARK-AND-ZERO-SHORTCUT-GATE.md](07-TESTING-PARITY-BENCHMARK-AND-ZERO-SHORTCUT-GATE.md) | 6-Gate Definition of Done, differential testing, anti-stub audit | Before declaring any port complete |
| [08-COPY-PASTE-EXAMPLES-AND-TEMPLATES.md](08-COPY-PASTE-EXAMPLES-AND-TEMPLATES.md) | Verified `.cl` package, binary I/O, CLI, and reference project skeletons | When scaffolding new packages or modules |

---

## 2. Canonical Ecosystem Paths

- **Cluster Workspace & Stdlib Root:** `/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang`
  - Standard Library: `/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/std`
  - Compiler & CLI Binaries: `cl`, `cl2`, `cl-il` (also on `PATH` / `~/.local/bin/`)
- **Cluster Organization Repositories:** `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org`
  - Packages Registry Repo: `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages`
  - Transpiler & IR Pipeline: `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/cluster-anything`
  - Reference Native Flagship Ports: `git/`, `curl/`, `redis/`, `ripgrep/`, `ssg/`, `minimind/`, `forma/`, `cl-ports/`

---

## 3. Copy-Paste Master System Prompt for Qwen-4-35B-A3B

Use this exact prompt when launching `Qwen-4-35B-A3B` on a new repository conversion task:

```text
You are an expert Cluster-Lang (`.cl`) systems compiler engineer.
Before writing a single line of code, read all files in:
`/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/qwen-4-35B-3A-instruction/`

Your mission is to convert `<SOURCE_REPO>` into a 100% pure, working, standalone Cluster (`.cl`) project at `<TARGET_DIR>` using `cluster-anything`, `std/`, `cl`, and `cl-il`:
1. STRICT ZERO-SHORTCUT POLICY: Do not leave TODOs, mock functions, stub returns, or Python/Rust runtime wrappers. Implement every core feature, data structure, CLI flag, parser, math kernel, and test natively in `.cl`.
2. STRICT CLUSTER SYNTAX: Follow `01-CLUSTER-LANGUAGE-BIBLE.md` and `02-COMPILER-TRAPS-AND-GOTCHAS.md` strictly. Never write Python `def`/`class`/`try`, Rust `{ }` blocks, dotted `import a.b`, or reassign `&vec` parameters via `=`.
3. MISSING PACKAGES PROTOCOL (`05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md`): If any third-party library used by `<SOURCE_REPO>` is missing from `std/` and `cluster-lang-org/packages/`, build a complete pure-`.cl` implementation BOTH inside `<TARGET_DIR>` (`src/vendor/<pkg>/`) AND as a standalone verified package under `/media/alamgir-zk/debian13-hdd/alamgir-zk/zk-company/cluster-lang-org/packages/cl-<pkg>/` (or symlink repo + `packages/cl-<pkg>`).
4. BOTTOM-UP WAVE DISCIPLINE: Translate leaf modules first, verify every module with `cl check`, then wire higher layers, build `bin/<name>` with `cl build -O2`, pass comprehensive unit tests (`tests/test_*.cl`), and run differential parity tests comparing your binary outputs directly against the upstream software.
```
