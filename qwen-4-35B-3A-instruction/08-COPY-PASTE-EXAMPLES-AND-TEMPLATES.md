# 08 — Verified Copy-Paste Templates & Real Project Examples for Qwen-4-35B-A3B

> These templates obey ALL syntax rules in `01` and avoid ALL traps in `02`. Use them as your exact structural skeleton.

---

## Template 1 — Complete Missing Package Skeleton (Dual Root + `packages/cl-<pkg>/`)

File: `src/<pkg>.cl`:
```cl
// Pure Cluster module `cl-<pkg>`: real implementation (no stubs!)

import "std/fs"
import "std/fmath"

model PkgRecord:
    key: string
    score: float
    flags: int

model PkgRegistry:
    items: vector[PkgRecord]
    index: dict[string, int]

fn pkg_registry_new() -> PkgRegistry:
    return PkgRegistry(vector[PkgRecord](), dict[string, int]())

fn pkg_add(&reg: PkgRegistry, key: string, score: float, flags: int) -> int:
    if reg.index.has(key) == 1:
        idx := reg.index[key]
        reg.items[(idx)] = PkgRecord(key, score, flags)
        return idx
    idx := list_size(reg.items)
    reg.items.push(PkgRecord(key, score, flags))
    reg.index[key] = idx
    return idx

fn pkg_get_score(&reg: PkgRegistry, key: string, dflt: float = 0.0) -> float:
    if reg.index.has(key) != 1:
        return dflt
    return reg.items[reg.index[key]].score
```

Test file: `tests/test_<pkg>.cl`:
```cl
import "../src/<pkg>"

fn main():
    r := pkg_registry_new()
    pkg_add(r, "alpha", 0.95, 1)
    pkg_add(r, "alpha", 0.99, 2)
    sc := pkg_get_score(r, "alpha", -1.0)
    assert(sc > 0.98 and sc < 1.0, "Score update mismatch")
    assert(pkg_get_score(r, "missing", -1.0) < 0.0, "Missing fallback mismatch")
    put "ALL_PKG_TESTS=PASS"
```

---

## Template 2 — Binary File I/O + Zlib + CRC32 Helper (`std/compress` + `std/fs`)

```cl
import "std/compress"
import "std/fs"

extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fread(buf: ptr, sz: int, count: int, fp: ptr) -> int
extern fn fseek(fp: ptr, offset: int, whence: int) -> int
extern fn ftell(fp: ptr) -> int
extern fn fclose(fp: ptr) -> int

// Binary-safe read (handles NUL bytes \0 properly unlike read_text)
fn read_file_bytes(path: string) -> vector[int]:
    out := vector[int]()
    unsafe:
        fp := fopen(str_cstr(path), str_cstr("rb"))
        if fp == null:
            return out
        fseek(fp, 0, 2)
        sz := ftell(fp)
        fseek(fp, 0, 0)
        if sz > 0:
            buf := mem_alloc(sz)
            got := fread(buf, 1, sz, fp)
            i := 0
            while i < got:
                out.push(ptr_read_u8(ptr_add(buf, i)))
                i = i + 1
        fclose(fp)
    return out

fn write_compressed_blob(path: string, &raw: vector[int]) -> int:
    zl := zlib_compress(raw)
    return file_write_bytes(path, zl)
```

---

## Template 3 — Standard CLI Entrypoint (`src/main.cl`)

```cl
import "std/fs"
import "pkg_core"

fn print_help():
    put "my-tool 1.0.0"
    put "USAGE: my-tool <command> [args]"
    put "  run <input> [--out FILE]"
    put "  info"

fn arg_val(&args: vector[string], flag: string, dflt: string) -> string:
    i := 0
    while i + 1 < list_size(args):
        if args[i] == flag:
            return args[i + 1]
        i = i + 1
    return dflt

fn has_flag(&args: vector[string], flag: string) -> int:
    i := 0
    while i < list_size(args):
        if args[i] == flag:
            return 1
        i = i + 1
    return 0

fn main():
    argc := sys_argc()
    if argc < 1:
        print_help()
        sys_exit(0)

    // Note: sys_arg(0) is the FIRST argument/subcommand!
    cmd := sys_arg(0)
    args := vector[string]()
    i := 1
    while i < argc:
        args.push(sys_arg(i))
        i = i + 1

    if cmd == "--help" or cmd == "-h" or cmd == "help":
        print_help()
        sys_exit(0)
    if cmd == "--version" or cmd == "-v":
        put "my-tool 1.0.0"
        sys_exit(0)
    if cmd == "run":
        out_p := arg_val(args, "--out", "out.txt")
        write_text(out_p, "done\n")
        sys_exit(0)

    put "ERR: unknown command '" + cmd + "'"
    sys_exit(1)
```

---

## Template 4 — Reference Real Ports Already Built in `cluster-lang-org`

Inspect these real passing codebases when Qwen needs concrete production examples:
1. **`cluster-lang-org/git/`** — C -> LLVM IR (`src/ir/{varint,hex_ll,sha256,levenshtein,linear_assignment}.cl`) + pure-Cluster Git object DB, `.git/index` binary parser, refs, diff, plumbing/porcelain CLI (`cl build src/main.cl -O2 -o bin/cluster-git`).
2. **`cluster-lang-org/minimind/`** — Python -> pure-Cluster LLM training/serving (`GQA`, `YaRN RoPE`, `SwiGLU`, `MoE`, `LoRA`, `DPO`, `Distill`, `PPO`, `GRPO`, `BPE`, `OpenAI SSE`, `222K` binary).
3. **`cluster-lang-org/forma/`** — Rust -> pure-Cluster 3D CAD engine (`primitives`, `CSG`, `DFM lint`, `STL/OBJ/GLB/STEP/3MF`, `PNG rasterizer`, `SVG draw`, `Sculta-Pipe DSL`, `MCP server`, `246K` binary).
4. **`cluster-lang-org/ssg/`**, **`curl/`**, **`redis/`**, **`ripgrep/`** — Standalone CLI and network ports.
