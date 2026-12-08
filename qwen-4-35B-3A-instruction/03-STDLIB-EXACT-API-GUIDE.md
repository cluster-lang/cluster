# 03 — Cluster Standard Library (`std/`) Exact Verified API Guide

> Always map foreign language imports to Cluster `std/` **before** deciding whether a package is missing.  
> Base path: `/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang/std/`

---

## 1. Verified High-Usage `std/` Modules & Exact Signatures

### A. Filesystem & OS (`import "std/fs"`, `import "std/sys"`)
From `std/fs`:
- `ensure_dir(path: string) -> int` (creates parent dirs recursively!)
- `path_exists(path: string) -> int` (`1` if exists, `0` otherwise)
- `dir_exists(path: string) -> int` (`1` if directory)
- `list_dir(path: string) -> vector[string]`
- `read_text(path: string) -> string`
- `write_text(path: string, content: string) -> int`
- `copy_file(src: string, dst: string) -> int`
- `remove_file(path: string) -> int`
- `real_path(path: string) -> string`
- `file_mtime_ns(path: string) -> int`
- Builtin binary write: `file_write_bytes(path: string, &data: vector[int]) -> int`

From `std/sys`:
- Direct Linux syscalls (`sys_open_str`, `sys_read`, `sys_write`, `sys_close`, `sys_lseek`, `sys_mkdir`, `sys_unlink`, `sys_rename`, `sys_mmap_anon`, `sys_munmap`, `sys_unix_time_s`, `sys_monotonic_ns`, `sys_nanosleep`, `sys_getpid`, `sys_socket`, `sys_bind`, `sys_listen`, `sys_accept`, `sys_epoll_create1`, `sys_epoll_ctl`, `sys_epoll_wait`).

### B. Floating-Point Math (`import "std/fmath"`) — Pure Cluster, Zero `libm` Dependency
- `fmath_fabs(x: float) -> float`
- `fmath_floor(x: float) -> float`, `fmath_ceil(x: float) -> float`, `fmath_round(x: float) -> float`
- `fmath_fmod(x: float, y: float) -> float`
- `fmath_sqrt(x: float) -> float`
- `fmath_exp(x: float) -> float`, `fmath_log(x: float) -> float`, `fmath_log2(x: float) -> float`, `fmath_log10(x: float) -> float`
- `fmath_pow(a: float, b: float) -> float`
- `fmath_sin(x: float) -> float`, `fmath_cos(x: float) -> float`, `fmath_tan(x: float) -> float`
- `fmath_atan(x: float) -> float`, `fmath_atan2(y: float, x: float) -> float`
- `fmath_asin(x: float) -> float`, `fmath_acos(x: float) -> float`
- `fmath_sinh(x: float) -> float`, `fmath_cosh(x: float) -> float`, `fmath_tanh(x: float) -> float`, `fmath_erf(x: float) -> float`

### C. Compression & Checksums (`import "std/compress"`)
- `zlib_compress(&data: vector[int]) -> vector[int]` (RFC 1950 zlib stream!)
- `zlib_decompress(&zl: vector[int]) -> vector[int]`
- `crc32(&data: vector[int]) -> int` (IEEE CRC-32 — works directly for PNG chunks, gzip, ZIP!)

### D. JSON (`import "std/json"`)
- `json_quote(s: string) -> string` (returns JSON-escaped quoted `"..."`)
- `json_encode_int(val: int) -> string`, `json_encode_bool(val: int) -> string`
- `json_parse(src: string) -> JsonDoc` (`doc.ok == 1`, `doc.root`, `doc.jget(node, key)`, `doc.get_str(node, key, dflt)`, `doc.as_int(node)`, `doc.as_str(node)`)
- Quick scalar helpers (works on flat JSON strings without full tree walking):
  - `json_find_str(raw: string, key: string) -> string`
  - `json_find_int(raw: string, key: string) -> int`

### E. TCP Networking & HTTP/1.1 (`import "std/net"`, `import "std/http"`)
From `std/net`:
- `tcp_listen(port: int) -> int`, `tcp_accept(listen_fd: int) -> int`, `tcp_connect(host: string, port: int) -> int`
- `tcp_read(fd: int, max_bytes: int) -> string`, `tcp_write(fd: int, data: string) -> int`, `tcp_close(fd: int)`
- `net_tcp_listen_pure(port: int) -> int`, `net_tcp_accept_pure(listen_fd: int) -> int`
- `net_tcp_send_bytes(fd: int, &data: vector[int]) -> int`, `net_tcp_recv_bytes(fd: int, max_bytes: int) -> vector[int]`

From `std/http`:
- `http_parse_request(raw: string) -> HttpParsedRequest` (`.method`, `.path`, `.body`, etc.)
- `http_build_response(status_code: int, ctype: string, body: string, keep_alive: int) -> string`
- `http_client_get(host: string, port: int, path: string) -> HttpResponse`
- `http_client_post(host: string, port: int, path: string, ctype: string, body: string) -> HttpResponse`
- `http_status_text(code: int) -> string`

### F. Tensors, Linear Algebra, AI, Crypto, Regex, Parse, SQL
- **`std/tensor`**: `zeros`, `ones`, `fill`, `eye`, `matmul`, `transpose`, `relu`, `gemm_tiled`, `quantize_q8_0`, `quantize_q4_0`, `f32_to_f8_e4m3`, `rmsnorm`, `rope`, `flash_attention`, `swiglu`
- **`std/linalg`**: `Matrix` (`mat_zeros`, `mat_eye`, `mat_from`, `mat_mul`, `mat_transpose`, `mat_lu_solve`, `mat_det`, `mat_cholesky`, `mat_qr`, `mat_eigen_sym_jacobi`, `mat_svd`, `SparseCsr`, `csr_cg_solve`, `lp_simplex_max`)
- **`std/ai/`**: Verified compiling modules: `autograd` (`Tape`), `optimizer` (`AdamW`, `MuonState`, `get_cosine_schedule_with_warmup`), `attention` (`flash_attention2_forward`, `flash_attention2_backward`, `PagedKvCache`), `loss`, `layernorm`, `feedforward`, `embedding`, `gguf`, `safetensors`, `server`, `trainer`.
  *(CAUTION: Do NOT import `std/ai/tokenizer.cl` or `std/ai/training.cl` — those two legacy stdlib files fail `cl check` on `v1.0.0`. Write clean BPE/training logic in your project using `01-CLUSTER-LANGUAGE-BIBLE.md` or import `cl-minimind`!)*
- **`std/crypto`**: `sha1`, `sha256`, BLAKE3, SHA3, AES-128-GCM, Ed25519, ML-KEM-768 *(Note: `sha1(s: string)` stops on NUL byte `0x00`; for binary byte vectors like Git objects or packfiles, iterate SHA-1 over `vector[int]` directly).*
- **`std/regex`**, **`std/parse`** (PEG parser combinators `peg_new`, `peg_lit`, `peg_seq`, `peg_parse`), **`std/csv`**, **`std/yaml`**, **`std/sql`**, **`std/tls`**, **`std/http2`**, **`std/grpc`**, **`std/gfx`**, **`std/ui/ui`**.

---

## 2. Foreign Dependency -> `std/` Mapping Quick Table

| Source Ecosystem Imports | Use This Cluster `std/` Module | Extra Helper Needed? |
|---|---|---|
| `os`, `pathlib`, `shutil`, `glob`, `std::fs` | `std/fs` + `std/sys` | `fopen`/`fread` only for binary `\0` files |
| `math`, `cmath`, `std::f64`, `<math.h>` | `std/fmath` | Decimal `parse_float` / `fmt_float` |
| `json`, `ujson`, `serde_json`, `encoding/json`, `cJSON` | `std/json` | Array/float extraction if nested |
| `zlib`, `gzip`, `flate2`, `<zlib.h>`, `crc32` | `std/compress` | Binary `vector[int]` byte buffer |
| `http`, `urllib`, `fastapi`, `uvicorn`, `hyper`, `net/http` | `std/http` + `std/net` | Custom SSE / JSON route handlers |
| `hashlib`, `sha2`, `ring`, `openssl` (SHA/AES/TLS) | `std/crypto` + `std/tls` | Byte-vector wrapper for `\0` safety |
| `numpy` (2D), `torch` tensor primitives, `nalgebra` | `std/tensor` + `std/linalg` | Reverse-mode autograd or domain layers |
| `re`, `regex`, `regex-lite` | `std/regex` / `std/parse` | — |
| `sqlite3`, `rusqlite` | `std/sql` | — |
| `yaml`, `serde_yaml`, `csv` | `std/yaml`, `std/csv` | — |

If a required library is NOT in the table above AND NOT in `cluster-lang-org/packages/`, **STOP and follow [05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md](05-MISSING-PACKAGES-AND-PACKAGES-REPO-SOP.md)** to build it properly!
