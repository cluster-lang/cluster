# 02 — Compiler Traps & Runtime Pitfalls (`zkc2` / `cl-il`) — READ CAREFULLY

> Every rule on this page prevents a **real compiler error or runtime crash** observed directly in `zkc2` (`cl v1.0.0`) and `cl-il`. Follow every single rule blindly — it will eliminate 90% of bugs on the first try.

---

### TRAP 1: Assigning `&param = new_value` Does NOT Resize Caller's `vector` or Replace Struct!
**Symptom:** Caller passes empty `out := vector[float]()`, helper does `out = mm_zeros(100)`, caller sees `list_size(out) == 0` -> `SIGABRT malloc(): corrupted top size` or out-of-bounds crash!  
**Why:** `&out: vector[T]` lets you mutate elements (`out[(i)] = x`) and append (`out.push(x)`), NOT replace the caller's vector header via `out = other_vec`! Same for `&cur: MyModel` when doing `cur = transform(cur)` and returning `cur` (`SIGSEGV`).

- **WRONG:**
  ```cl
  fn fill_out(&out: vector[float], n: int):
      out = mm_zeros(n)     // BUG: caller `out` stays empty!
  ```
- **RIGHT (Option A — mutate via `.push()` / `[(i)]`):**
  ```cl
  fn fill_out(&out: vector[float], n: int):
      while list_size(out) < n:
          out.push(0.0)
      i := 0
      while i < n:
          out[(i)] = 1.0
          i = i + 1
  ```
- **RIGHT (Option B — clone/allocate locally & return by value):**
  ```cl
  fn apply_op(&cur: PolyMesh) -> PolyMesh:
      res := fm_mesh_clone(cur)
      fm_translate(res, 1.0, 0.0, 0.0)
      return res
  ```

---

### TRAP 2: Slice vs String Comparison (`error[E3012]: cannot compare 'slice' and 'string' with '=='`)
**Symptom:** Writing `if s[0:2] == "<|"` or `if path[(n - 4):n] == ".glb":` fails `cl check` with `E3012`.  
**Why:** `s[a:b]` produces a `slice` in some expression contexts, not a `string` compatible with `==`.

- **RIGHT:** Always compare bytes via `byte_at(s, idx)`, use `substring(s, start, len)`, or write small pure helpers:
  ```cl
  fn ends_with(s: string, suf: string) -> int:
      ns := len(s)
      nf := len(suf)
      if ns < nf:
          return 0
      off := ns - nf
      i := 0
      while i < nf:
          if byte_at(s, off + i) != byte_at(suf, i):
              return 0
          i = i + 1
      return 1
  ```

---

### TRAP 3: Use-After-Move in Constructors (`error[E4001]: use of moved value`)
**Symptom:** Writing:
```cl
return MiniMindModel(emb, mm_zeros(list_size(emb)), ...)
```
fails `E4001: use of moved value 'emb'`! Same when building a struct `S(specials)` then looping `i < list_size(specials)`.  
**Why:** Passing `emb` by value into `MiniMindModel(emb, ...)` moves `emb`; subsequent arguments or statements cannot touch `emb`!

- **RIGHT:** Compute scalars BEFORE constructing the model, or read from the constructed struct field (`tok.special_list`):
  ```cl
  emb_n := list_size(emb)
  return MiniMindModel(emb, mm_zeros(emb_n), mm_zeros(emb_n))
  ```

---

### TRAP 4: Returning Borrowed `&param` Into Caller's Variable (`SIGSEGV`)
**Symptom:**
```cl
fn step(&cur: PolyMesh) -> PolyMesh:
    ...
    return cur   // WRONG: `cur` is a borrowed `&` reference!
```
Called as `mesh = step(mesh)` -> memory corruption / segfault when freeing or overwriting `mesh`!

- **RIGHT:** Never `return param` for a `&param`. Either make the function `fn step(&cur: PolyMesh):` (void, mutating fields/vectors in-place), OR return `fm_mesh_clone(cur)` (or a newly constructed value).

---

### TRAP 5: Double-Quoted Strings Interpolate `{var}`
**Symptom:** `"hello {name}"` compiles interpolation! Writing `"struct Foo { int x; }"` causes parser errors looking for variable `int` inside `{...}`!  
**Why:** Every `{...}` inside `"..."` triggers string interpolation unless handled carefully. Note: JSON like `"{\"id\":1}"` works ONLY when `{` is followed by `\"` (not an identifier), OR build braces safely using `chr(123)` (`{`) and `chr(125)` (`}`) whenever emitting code, CSS, HTML, or templates!

---

### TRAP 6: NEVER Call `mem_free()` on `mem_alloc()` Pointers
**Symptom:** `SIGSEGV` or glibc heap corruption (`malloc(): corrupted top size` / double free) when calling `mem_free(p)` on buffers allocated with `mem_alloc` inside lifted C code or manual `unsafe:` helpers.  
**Rule:** Let arena allocations live or reuse fixed buffers; NEVER call `mem_free()` inside `unsafe:` blocks. And when writing 32-bit integers (`i32*`) in lifted LLVM IR, use `ptr_write_i32(p, v)` / `ptr_read_i32(p)` (NOT 64-bit `ptr_write`, which corrupts neighboring `i32` array slots!).

---

### TRAP 7: Binary Buffers (`\0` Bytes) MUST Use `vector[int]`, NEVER `string`!
**Why:** Cluster `string` wraps NUL-terminated C strings. Git loose objects (`blob 5\0hello`), `.git/index`, zlib compressed streams, binary `.stl`, `.glb`, `.png`, `.safetensors`, `.gguf` ALL contain `0x00` bytes! Storing them in `string` truncates data at the first `0x00`.

- **RIGHT Binary Pattern:**
  - Store binary bytes in `vector[int]` (`0..255` values).
  - Read binary files with `fopen(..., "rb") + fseek + ftell + fread + ptr_read_u8`.
  - Write binary files with `file_write_bytes(path, vec_of_ints)`.
  - Pass binary buffers to `std/compress` (`zlib_compress(&data)`, `zlib_decompress(&zl)`, `crc32(&data)`) and custom byte-vector SHA-1/SHA-256 routines.

---

### TRAP 8: Vector Element Write Syntax `v[(idx)] = val` Inside Structs/Nested Loops
**Symptom:** `m.layers[l].w[i] = val` can misparse or reject depending on field nesting; `m.layers[l].w[(i)] = val` and `dp[(r * cols + c)] = val` ALWAYS parse cleanly!  
Also copy nested struct elements cleanly before assigning back if needed (`tmp := vec[i]; ... vec[(i)] = tmp`).

---

### TRAP 9: CLI Arguments Start at `sys_arg(0)`, NOT Program Name!
**Symptom:** Checking `cmd := sys_arg(1)` skips the subcommand and breaks when invoked as `./bin/myapp init`!  
**Truth:** In Cluster compiled binaries:
- `sys_argc()` = number of arguments AFTER program binary path.
- `sys_arg(0)` = first argument (e.g. `"init"`, `"--version"`, `"eval"`).

---

### TRAP 10: Compiler & Driver Build Caches (`~/.cache/cluster/build/*`) & Single-Line Loops
1. If you modify `std/` or upgrade `cl`/`cl2`/`cl-il`, clear `/home/alamgir-zk/.cache/cluster/build/*` so stale cached `.o` files aren't reused.
2. Never put statements after a colon on the same line (`while i < n: x = x + 1; i = i + 1` -> `i = i + 1` executes outside the loop!). Always use newlines + 4-space indentation.
3. Never leave top-level symbol name collisions across imported files (`import "a"`, `import "b"` both defining `fn helper()`). Prefix every module's symbols cleanly (`mm_*`, `fm_*`, `sb_*`, `git_*`).
4. Never define non-trivial runtime constructors at module global scope (`g_map := dict[string, int]()`) if compiling through `cl-il` standalone targets — instantiate inside functions (`new_state()`).
5. Always verify `float` conversions: `to_float(i)` converts **`int -> float` only**, NOT `string -> float`! Write a small `parse_float(s: string) -> float` helper (see `03-STDLIB-EXACT-API-GUIDE.md`).
