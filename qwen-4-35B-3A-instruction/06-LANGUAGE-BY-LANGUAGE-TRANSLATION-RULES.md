# 06 — Language-by-Language Translation Rules into Pure Cluster (`.cl`)

> Quick exact idioms for **Qwen-4-35B-A3B** so foreign language habits NEVER leak into `.cl` output.

---

## 1. Python -> Pure Cluster

| Python Construct | Pure Cluster (`.cl`) Exact Idiom |
|---|---|
| `def f(x, y=1):` | `fn f(x: int, y: int = 1) -> int:` |
| `class Config:` + `__init__` | `model Config:` + `fn config_new(...) -> Config:` |
| `self.arr = []` | `arr := vector[float]()` |
| `d = {}`; `k in d`; `d.get(k, 0)` | `d := dict[string, int]()`; `d.has(k) == 1`; `if d.has(k) == 1: v = d[k]` |
| `len(list)`, `list.append(v)` | `list_size(vec)`, `vec.push(v)` |
| `text.startswith("ab")` / `s[-4:] == ".py"` | Compare `byte_at(s, ...)` or helper `starts_with` / `ends_with` (**never slice `==`**) |
| `"\n".join(parts)` | Explicit `while` accumulation (`out = out + ...`) |
| `try: ... except:` | Return `Result[T, string]` or `(ok: int, err: string)` status struct |
| `with open(p, "rb") as f:` | Binary: `sb_read_file_bytes(p)` (`fopen`+`fread` into `vector[int]`); Text: `read_text(p)` |
| `import json; json.loads(s)` | `import "std/json"` -> `json_parse(s)` or `json_find_str` / `json_find_int` |
| `np.zeros((r, c))` / `torch.Tensor` | `vector[float]` flat `[r * cols + c]` or `std/tensor` (`zeros`, `matmul`, `rmsnorm`, `rope`) |
| `raise ValueError("msg")` | Return explicit error struct (`EvalResult(0, "msg")`), `put "ERR: msg"`, `sys_exit(1)` |
| Python decorators (`@dataclass`) | `model` + explicit helper constructors |

---

## 2. Rust -> Pure Cluster

| Rust Construct | Pure Cluster (`.cl`) Exact Idiom |
|---|---|
| `use serde::{Serialize, Deserialize};` | Drop proc-macro; write explicit `to_json(&m) -> string` & `from_json(raw)` via `std/json` |
| `struct Mesh { vx: Vec<f64> }` | `model Mesh:\n    vx: vector[float]` |
| `impl Mesh { fn len(&self) -> usize }` | Prefer namespaced functions `fn mesh_len(&m: Mesh) -> int:` (avoids cross-model method collisions) |
| `enum Res { Ok(i32), Err(String) }` | `enum Res:\n    Ok(v: int)\n    Err(e: string)` matched via `match r:\n    case Ok(v):\n        ...\n    case Err(e):\n        ...` |
| `x.clamp(0.0, 1.0)` / `.sqrt()` / `.sin_cos()` | Use `if x < 0.0: x = 0.0` + `fmath_sqrt(x)`, `fmath_sin(x)`, `fmath_cos(x)` (`std/fmath`) |
| `let (s, c) = a.sin_cos();` | `s := fmath_sin(a)` + `c := fmath_cos(a)` (**no tuple destructuring on custom fns unless tuple-typed!**) |
| `v as f32` / `v as usize` | Use `to_int(f)`, `to_float(i)`, bitmasks `& 255` (`_f32_bits` encoder when writing IEEE-754 binary bytes) |
| `&mut Vec<T>` reassigned via `*v = ...` | **NEVER** `v = new_v` on `&v`! Use `.push()` / `v[(i)] = x` or return new `vector[T]` |
| `for (i, item) in v.iter().enumerate()` | Explicit `i := 0; while i < list_size(v): item := v[i]; ... i = i + 1` |
| `match args[0].as_str()` | Clean `if args[0] == "...": ... elif ...:` chain |

---

## 3. C / C++ -> Pure Cluster (+ `cl-il` LLVM IR Lift)

| C / C++ Construct | Pure Cluster (`.cl`) Exact Idiom |
|---|---|
| `clang -S -emit-llvm -O1` self-contained kernel | Run `cl-il lift file.ll out.cl`, fix `free` no-op & `ptr_write_i32`, verify `cl check` |
| `uint8_t buf[]` / binary structs | `vector[int]` (`0..255`), pack/unpack BE/LE ints with `>>` and `& 255` |
| `char *str` NUL-terminated | `string` (ONLY for printable/non-binary text; NEVER for binary data with `\0`!) |
| `struct Node { int val; struct Node *next; }` | Arena-indexed flat `vector[Node]` (`idx: int`, `-1` for null!) — leak-free and fast |
| `switch (x) { case 0: ... break; }` | `if x == 0: ... elif ...:` |
| `for (int i = 0; i < n; i++)` | `i := 0` + `while i < n: ... i = i + 1` |
| `<zlib.h>` / OpenSSL `SHA1`/`SHA256` | `import "std/compress"` (`zlib_compress`, `zlib_decompress`, `crc32`) + pure `.cl` / `std/crypto` |
| `<stdio.h>` `FILE*` binary I/O | `extern fn fopen/fread/fseek/ftell/fclose` inside `unsafe:` + `file_write_bytes` |
| `argv[0]`, `argv[1]`, `argc` | Cluster `sys_arg(0)` = first CLI arg (`argv[1]` in C!), `sys_argc()` = user arg count |

---

## 4. Go / Java / TypeScript -> Pure Cluster

- **Go**: `goroutine`/`chan` -> `std/sync` / `async fn` + `spawn`; `if err != nil` -> `Result[T, E]` or status bool/err struct; `[]byte` -> `vector[int]`; `encoding/json` -> `std/json`; `net/http` -> `std/net` + `std/http`.
- **Java**: Interfaces -> `contract`; classes + inheritance -> flat composition of `model`s + namespaced `fn`; `ArrayList<T>` -> `vector[T]`; `HashMap<K,V>` -> `dict[K, V]`; exceptions -> `Result[T, string]`.
- **TypeScript/JS**: Drop runtime `any` / dynamic object bags; define explicit typed `model`s for every JSON schema/API payload; `JSON.stringify` -> `json_quote` + explicit string building; `Buffer`/`Uint8Array` -> `vector[int]`; `fetch`/HTTP -> `std/http`.
