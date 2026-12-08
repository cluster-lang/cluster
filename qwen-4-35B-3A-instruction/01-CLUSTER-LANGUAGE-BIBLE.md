# 01 — Cluster Language (`.cl`) Exact Reference Bible for Qwen-4-35B-A3B

> **Strict Rule:** Cluster is **indentation-based (4 spaces per level, NO curly braces `{ }` for code blocks, NO semicolons `;`)**. Do NOT mix Python, Rust, or C syntax into `.cl`. When in doubt, follow the exact templates below—every single pattern here is verified against `zkc2` (`cl v1.0.0`).

---

## 1. File Layout & Imports

Every `.cl` file puts **imports at the top** using **quoted string paths** (NEVER Python `import a.b` or Rust `use a::b;`):

```cl
import "std/fs"
import "std/fmath"
import "std/json"
import "std/compress"
import "../core/strbuf"
import "tokenizer"
```

- Relative imports omit `.cl` or include `.cl` (`import "ops"` or `import "std/sync.cl"` — both work; omitting `.cl` on local modules is standard).
- **Import graph MUST be a strict DAG (no circular imports!).** If `a.cl` imports `b.cl`, `b.cl` must NEVER import `a.cl`. Split shared structs into `types.cl` / `config.cl`.

---

## 2. Primitive & Composite Types

| Type | Meaning | Example Literal / Init |
|---|---|---|
| `int` | 64-bit signed integer | `42`, `-1`, `0` |
| `i32`, `i64`, `u64` | Sized integers (for FFI / IR interop) | `x: i32 := 10` |
| `float` | 64-bit IEEE floating-point | `3.14159`, `0.0`, `1.0` |
| `bool` | Boolean | `true`, `false` |
| `string` | UTF-8/C-string (stops at NUL `\0`! Never store binary `\0` in `string`) | `"hello"` |
| `ptr` | Raw pointer (used inside `unsafe:` blocks / `extern fn`) | `null`, `mem_alloc(64)` |
| `vector[T]` | Growable dynamic array | `vector[int]()`, `[1, 2, 3]` |
| `dict[K, V]` | Hash map (`string` keys recommended) | `dict[string, int]()` |
| `set[T]` | Hash set | `set[int]()` |
| `Option[T]` | Optional value | `Some(5)`, `None` |
| `Result[T, E]` | Error-returning type | `Ok(val)`, `Err("msg")` |
| `tensor` / `Tensor` | 2D hardware-accelerated float tensor (`std/tensor`) | `zeros(4, 4)` |

---

## 3. Variable Declaration & Assignment

- **New variable (inferred type):** `count := 0` or `name := "git"`
- **New variable (explicit type):** `total: float := 0.0` or `let mut idx: int = 0`
  *(Prefer `name := val`! Variables initialized with `:=` CAN be reassigned with `=`. Avoid unused `let mut` to avoid warning `W003`.)*
- **Reassignment:** `count = count + 1` (use `=`, NOT `:=`, when mutating an existing variable!)
- **Compound operators:** Note `x = x + 1` ALWAYS compiles reliably across all `zkc2` backends (`+=` should be avoided in complex expressions; write `x = x + 1`).

---

## 4. Control Flow (Always Multi-Line Indented!)

### Conditionals
```cl
if score > 90:
    grade = "A"
elif score >= 80:
    grade = "B"
else:
    grade = "C"
```
Boolean operators are **`and`**, **`or`**, **`not`** (NEVER write `&&`, `||`, `!`!).  
Comparison operators: `==`, `!=`, `<`, `<=`, `>`, `>=`.

### Loops
```cl
i := 0
while i < list_size(items):
    item := items[i]
    if item == target:
        return i
    i = i + 1
```
Also supported:
```cl
for item in items:
    put item
```
And `break` / `continue` work inside `while` and `for`.  
**CRITICAL:** NEVER write single-line `while i < n: a; b`! Always indent body lines by 4 spaces on subsequent lines.

---

## 5. Functions & Reference Parameters (`&`)

```cl
// Value arguments + return type
fn add_scaled(a: float, b: float, s: float = 1.0) -> float:
    return a + b * s

// Void function (omit `-> ...`)
fn log_status(msg: string):
    put "[STATUS] " + msg

// Reference parameter `&` (borrows without moving ownership, allows in-place element mutation!)
fn vec_scale(&v: vector[float], factor: float):
    i := 0
    while i < list_size(v):
        v[(i)] = v[i] * factor
        i = i + 1
```

- Notice default parameters (`s: float = 1.0`) work cleanly when trailing!
- Pass non-primitive structs (`model`) and `vector[T]`/`dict[K, V]` by reference (`&m: MyModel`, `&v: vector[int]`) whenever a function reads them without consuming them or updates elements inside them!
- **Wait:** Read `02-COMPILER-TRAPS-AND-GOTCHAS.md` Trap #1 & #4 about `&` parameters before mutating sizes or returning `&` params!

---

## 6. Models (Structs), Methods (`impl`), Contracts & Enums

### `model` (Struct)
```cl
model Vec3:
    x: float
    y: float
    z: float
```
Construct using positional OR named arguments:
```cl
p := Vec3(1.0, 2.0, 3.0)
q := Vec3(x=1.0, y=2.0, z=3.0)
```
Modify fields directly: `p.x = 5.0`.

### Methods (`impl` or inline inside `model`)
```cl
impl Vec3:
    fn dot(&self, &other: Vec3) -> float:
        return self.x * other.x + self.y * other.y + self.z * other.z
```
**Important Compiler Advice:** When multiple `model` types have methods with identical short names (`new`, `get`, `set`) across big multi-file codebases, standalone namespaced functions (`fn v3_dot(&a: Vec3, &b: Vec3) -> float:`) are even clearer and eliminate any cross-module method-name ambiguity.

### `enum` & Exhaustive `match`
```cl
enum ParseStatus:
    Valid(count: int)
    Empty
    Failed(err: string)

fn describe(s: ParseStatus) -> string:
    match s:
        case Valid(n):
            return "ok:" + to_text(n)
        case Empty:
            return "empty"
        case Failed(e):
            return "err:" + e
```
Always make `match` exhaustive (`E3011` rejects missing variants!).

### `contract` (Traits / Interfaces)
```cl
contract Hashable:
    fn hash_code(&self) -> int
```

---

## 7. Vector & Dict Operations (Verified Syntax)

### `vector[T]`
```cl
nums := vector[int]()           // empty vector
items := ["a", "b", "c"]        // literal vector
nums.push(10)                   // OR list_push(nums, 10)
n := list_size(nums)            // length (NEVER rely on .len() for vectors; use list_size!)
v0 := nums[0]                   // read element
nums[(0)] = 99                  // WRITE element — ALWAYS use `vec[(idx)] = val`!
```
> **IMPORTANT RULE:** Notice `nums[(idx)] = val` (parentheses around `idx` inside brackets when writing to an indexed vector element, especially for structs/field vectors like `layers[l].w[(idx)] = val`)! Reading uses `nums[idx]`.

### `dict[K, V]`
```cl
m := dict[string, int]()
m["alpha"] = 1
if m.has("alpha") == 1:
    val := m["alpha"]
keys := m.keys()
vals := m.values()
cnt := len(m)
```

---

## 8. Built-in Functions & System Primitives

### Strings, Printing, Conversions
- `put expr` — prints `expr` + newline to stdout (`put "val=" + to_text(x)`).
- `len(s: string) -> int` — byte length of string `s`.
- `byte_at(s: string, i: int) -> int` — ASCII/byte integer `0..255` at index `i`.
- `chr(b: int) -> string` — 1-byte string from ASCII code (`chr(10)` = `"\n"`, `chr(123)` = `"{"`).
- `substring(s: string, start: int, length: int) -> string` — bounds-safe substring (`substring` takes **start, length**, whereas slice `s[start:end]` takes **start, end**!).
- `string_contains(hay: string, needle: string) -> int` — returns `1` if found, `0` otherwise.
- `to_text(x: int) -> string` — integer to ASCII decimal string. *(For floats, write/use a decimal formatter like `mm_fmt_float` / `fm_fmt` rather than relying on `to_text(float)`).*
- `to_int(s: string) -> int` — decimal string to integer.
- `to_float(i: int) -> float` — **converts an `int` to a `float`**! *(Note: `to_float` converts `int -> float`; to parse a string like `"3.14"` into a `float`, write/use a decimal string parser like `parse_float(s)`!)*

### Assertions & Process CLI
- `assert(cond_bool, "failure message")` — aborts non-zero if false.
- `sys_argc() -> int` — count of **user CLI arguments** passed AFTER the executable name!
- `sys_arg(i: int) -> string` — `i`-th CLI argument (`sys_arg(0)` is the **first argument/subcommand**, e.g. `"--version"` or `"init"`, NOT `argv[0]`).
- `sys_exit(code: int)` — exit process with status `code`.

### Unsafe Memory & C Interop (When Needed for Binary I/O or `cl-il`)
```cl
extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fread(buf: ptr, sz: int, count: int, fp: ptr) -> int
extern fn fclose(fp: ptr) -> int

fn read_byte_count(path: string) -> int:
    unsafe:
        fp := fopen(str_cstr(path), str_cstr("rb"))
        if fp == null:
            return -1
        buf := mem_alloc(128)
        got := fread(buf, 1, 128, fp)
        b0 := ptr_read_u8(buf)
        fclose(fp)
        return got
```
Key `unsafe:` builtins: `mem_alloc(bytes) -> ptr`, `ptr_add(p, offset) -> ptr`, `ptr_read(p) -> int`, `ptr_write(p, int_val)`, `ptr_read_u8(p) -> int`, `ptr_write_u8(p, byte)`, `ptr_read_i32(p) -> int`, `ptr_write_i32(p, i32_val)`, `str_cstr(s) -> ptr`, `cstr_to_str(p) -> string`, `ptr_to_int(p) -> int`, `int_to_ptr(v) -> ptr`.
*(See Trap #6 in `02-COMPILER-TRAPS-AND-GOTCHAS.md`: NEVER call `mem_free`!)*

---

## 9. Standard Project Structure (`cl.toml`)

```toml
[package]
name = "my_app"
version = "0.1.0"
entry = "src/main.cl"
lib = "src/my_app.cl"

[dependencies]
json = "std/json"
fmath = "std/fmath"
fs = "std/fs"
```

Commands:
```sh
cl check src/main.cl                   # Type & borrow check
cl build src/main.cl -O2 -o bin/app    # Build fast native ELF binary via cl-il
cl build tests/test_app.cl -o /tmp/t.out && /tmp/t.out
```
