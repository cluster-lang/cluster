// Cluster Standard Library: Pure-Cluster Compression Codecs (std/compress.cl)
// Zero libz / gzip subprocess dependency:
//   - CRC32 (IEEE 802.3) & Adler32
//   - RFC 1951 DEFLATE (compress: LZ77 + Fixed Huffman / Stored; decompress: Stored + Fixed + Dynamic Huffman)
//   - RFC 1952 Gzip & RFC 1950 Zlib
//   - RFC 8878 Zstandard Frame Codec

fn _cmp_u32_le(&out: vector[int], v: int):
    list_push(out, v & 255)
    list_push(out, (v >> 8) & 255)
    list_push(out, (v >> 16) & 255)
    list_push(out, (v >> 24) & 255)

fn _cmp_u32_be(&out: vector[int], v: int):
    list_push(out, (v >> 24) & 255)
    list_push(out, (v >> 16) & 255)
    list_push(out, (v >> 8) & 255)
    list_push(out, v & 255)

fn _cmp_read_u16_le(&b: vector[int], off: int) -> int:
    return (b[(off)] & 255) | ((b[(off + 1)] & 255) << 8)

fn _cmp_read_u32_le(&b: vector[int], off: int) -> int:
    b0 := b[(off)] & 255
    b1 := b[(off + 1)] & 255
    b2 := b[(off + 2)] & 255
    b3 := b[(off + 3)] & 255
    return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)

fn _cmp_read_u32_be(&b: vector[int], off: int) -> int:
    b0 := b[(off)] & 255
    b1 := b[(off + 1)] & 255
    b2 := b[(off + 2)] & 255
    b3 := b[(off + 3)] & 255
    return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3

fn cmp_str_to_bytes(s: string) -> vector[int]:
    out := vector[int]()
    n := string_length(s)
    i := 0
    while i < n:
        list_push(out, byte_at(s, i) & 255)
        i = i + 1
    return out

fn cmp_bytes_to_str(&b: vector[int]) -> string:
    n := list_size(b)
    if n == 0:
        return ""
    raw := mem_alloc(n + 1)
    i := 0
    while i < n:
        unsafe:
            ptr_write_u8(ptr_add(raw, i), b[(i)] & 255)
        i = i + 1
    unsafe:
        ptr_write_u8(ptr_add(raw, n), 0)
    res := str_from_parts(raw, n)
    cloned := "" + res
    mem_free(raw)
    return cloned

_crc32_tbl_addr: int := 0

fn _ensure_crc32_tbl() -> ptr:
    if _crc32_tbl_addr != 0:
        return int_to_ptr(_crc32_tbl_addr)
    tbl := mem_alloc(2048)
    i := 0
    while i < 256:
        c := i
        k := 0
        while k < 8:
            if (c & 1) != 0:
                c = ((c >> 1) & 2147483647) ^ 3988292384
            else:
                c = (c >> 1) & 2147483647
            k = k + 1
        unsafe:
            ptr_write(ptr_add(tbl, i * 8), c & 4294967295)
        i = i + 1
    _crc32_tbl_addr = ptr_to_int(tbl)
    return tbl

fn crc32(&data: vector[int]) -> int:
    tbl := _ensure_crc32_tbl()
    c := 4294967295
    n := list_size(data)
    i := 0
    while i < n:
        idx := (c ^ (data[(i)] & 255)) & 255
        tval := 0
        unsafe:
            tval = ptr_read(ptr_add(tbl, idx * 8))
        c = (((c >> 8) & 16777215) ^ tval) & 4294967295
        i = i + 1
    return (c ^ 4294967295) & 4294967295

fn crc32_str(s: string) -> int:
    tbl := _ensure_crc32_tbl()
    c := 4294967295
    n := string_length(s)
    i := 0
    while i < n:
        idx := (c ^ (byte_at(s, i) & 255)) & 255
        tval := 0
        unsafe:
            tval = ptr_read(ptr_add(tbl, idx * 8))
        c = (((c >> 8) & 16777215) ^ tval) & 4294967295
        i = i + 1
    return (c ^ 4294967295) & 4294967295

fn adler32(&data: vector[int]) -> int:
    s1 := 1
    s2 := 0
    n := list_size(data)
    i := 0
    while i < n:
        s1 = (s1 + (data[(i)] & 255)) % 65521
        s2 = (s2 + s1) % 65521
        i = i + 1
    return ((s2 << 16) | s1) & 4294967295

// --- LSB BitWriter for DEFLATE Encoding ---
fn _bw_push_bits(&out: vector[int], &state: vector[int], val: int, nbits: int):
    // state[0] = bit_buf, state[1] = bit_cnt
    bb := state[(0)]
    bc := state[(1)]
    mask := (1 << nbits) - 1
    bb = bb | ((val & mask) << bc)
    bc = bc + nbits
    while bc >= 8:
        list_push(out, bb & 255)
        bb = (bb >> 8) & 4294967295
        bc = bc - 8
    state[(0)] = bb
    state[(1)] = bc

fn _bw_push_bits_rev(&out: vector[int], &state: vector[int], code: int, nbits: int):
    rev := 0
    i := 0
    v := code
    while i < nbits:
        rev = (rev << 1) | (v & 1)
        v = v >> 1
        i = i + 1
    _bw_push_bits(out, state, rev, nbits)

fn _bw_flush(&out: vector[int], &state: vector[int]):
    if state[(1)] > 0:
        list_push(out, state[(0)] & 255)
        state[(0)] = 0
        state[(1)] = 0

fn _deflate_write_lit_fixed(&out: vector[int], &state: vector[int], sym: int):
    if sym <= 143:
        _bw_push_bits_rev(out, state, 48 + sym, 8)
    elif sym <= 255:
        _bw_push_bits_rev(out, state, 400 + (sym - 144), 9)
    elif sym <= 279:
        _bw_push_bits_rev(out, state, sym - 256, 7)
    else:
        _bw_push_bits_rev(out, state, 192 + (sym - 280), 8)

fn _deflate_emit_match_fixed(&out: vector[int], &state: vector[int], len_v: int, dist_v: int):
    // RFC 1951 Length codes (257..285)
    l_bases := [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    l_extra := [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    li := 28
    while li > 0 and l_bases[(li)] > len_v:
        li = li - 1
    _deflate_write_lit_fixed(out, state, 257 + li)
    if l_extra[(li)] > 0:
        _bw_push_bits(out, state, len_v - l_bases[(li)], l_extra[(li)])

    // RFC 1951 Distance codes (0..29)
    d_bases := [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    d_extra := [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    di := 29
    while di > 0 and d_bases[(di)] > dist_v:
        di = di - 1
    _bw_push_bits_rev(out, state, di, 5)
    if d_extra[(di)] > 0:
        _bw_push_bits(out, state, dist_v - d_bases[(di)], d_extra[(di)])

fn deflate_compress_stored(&data: vector[int]) -> vector[int]:
    out := vector[int]()
    n := list_size(data)
    if n == 0:
        list_push(out, 1)
        list_push(out, 0)
        list_push(out, 0)
        list_push(out, 255)
        list_push(out, 255)
        return out
    off := 0
    while off < n:
        blk := n - off
        bfinal := 1
        if blk > 65535:
            blk = 65535
            bfinal = 0
        list_push(out, bfinal)
        list_push(out, blk & 255)
        list_push(out, (blk >> 8) & 255)
        nlen := blk ^ 65535
        list_push(out, nlen & 255)
        list_push(out, (nlen >> 8) & 255)
        i := 0
        while i < blk:
            list_push(out, data[(off + i)] & 255)
            i = i + 1
        off = off + blk
    return out

fn deflate_compress(&data: vector[int]) -> vector[int]:
    n := list_size(data)
    if n < 8:
        return deflate_compress_stored(data)
    out := vector[int]()
    state := [0, 0]
    _bw_push_bits(out, state, 1, 1) // BFINAL = 1
    _bw_push_bits(out, state, 1, 2) // BTYPE = 01 (Fixed Huffman)

    // 4096-entry trigram hash table storing last seen index + 1 (0 = empty)
    htab := vector[int]()
    hi := 0
    while hi < 4096:
        list_push(htab, 0)
        hi = hi + 1

    i := 0
    while i < n:
        best_len := 0
        best_dist := 0
        if i + 3 <= n:
            h := (((data[(i)] & 255) * 131071) ^ ((data[(i + 1)] & 255) * 8191) ^ (data[(i + 2)] & 255)) & 4095
            prev1 := htab[(h)]
            htab[(h)] = i + 1
            if prev1 > 0:
                p := prev1 - 1
                dist := i - p
                if dist >= 1 and dist <= 32768:
                    max_l := n - i
                    if max_l > 258:
                        max_l = 258
                    ml := 0
                    while ml < max_l and (data[(p + ml)] & 255) == (data[(i + ml)] & 255):
                        ml = ml + 1
                    if ml >= 3:
                        best_len = ml
                        best_dist = dist
        if best_len >= 3:
            _deflate_emit_match_fixed(out, state, best_len, best_dist)
            // Insert intermediate trigrams to keep hash warm
            step := 1
            while step < best_len and i + step + 3 <= n:
                hs := (((data[(i + step)] & 255) * 131071) ^ ((data[(i + step + 1)] & 255) * 8191) ^ (data[(i + step + 2)] & 255)) & 4095
                htab[(hs)] = i + step + 1
                step = step + 1
            i = i + best_len
        else:
            _deflate_write_lit_fixed(out, state, data[(i)] & 255)
            i = i + 1

    _deflate_write_lit_fixed(out, state, 256) // EOB
    _bw_flush(out, state)
    if list_size(out) > n + 5:
        return deflate_compress_stored(data)
    return out

// --- RFC 1951 DEFLATE Decompressor (Stored + Fixed + Dynamic Huffman) ---
// reader state rs: [byte_pos, bit_buf, bit_cnt]
fn _br_need(&src: vector[int], &rs: vector[int], nbits: int):
    src_len := list_size(src)
    while rs[(2)] < nbits and rs[(0)] < src_len:
        b := src[(rs[(0)])] & 255
        rs[(0)] = rs[(0)] + 1
        rs[(1)] = rs[(1)] | (b << rs[(2)])
        rs[(2)] = rs[(2)] + 8

fn _br_read(&src: vector[int], &rs: vector[int], nbits: int) -> int:
    if nbits == 0:
        return 0
    _br_need(src, rs, nbits)
    v := rs[(1)] & ((1 << nbits) - 1)
    rs[(1)] = (rs[(1)] >> nbits) & 4294967295
    rs[(2)] = rs[(2)] - nbits
    return v

fn _br_align(&rs: vector[int]):
    skip := rs[(2)] & 7
    if skip > 0:
        rs[(1)] = (rs[(1)] >> skip) & 4294967295
        rs[(2)] = rs[(2)] - skip
    // Put back any whole unused buffered bytes so byte reads stay aligned
    while rs[(2)] >= 8:
        rs[(0)] = rs[(0)] - 1
        rs[(2)] = rs[(2)] - 8
    rs[(1)] = 0
    rs[(2)] = 0

// Canonical Huffman table represented in flat vectors:
// counts[0..15], symbols[...], sorted canonical array built per RFC 1951 Section 3.2.2
fn _huff_build(&lengths: vector[int], num_syms: int, &counts: vector[int], &syms: vector[int]):
    while list_size(counts) > 0: list_pop(counts)
    while list_size(syms) > 0: list_pop(syms)
    i := 0
    while i <= 15:
        list_push(counts, 0)
        i = i + 1
    i = 0
    while i < num_syms:
        l := lengths[(i)]
        if l > 0 and l <= 15:
            counts[(l)] = counts[(l)] + 1
        list_push(syms, 0)
        i = i + 1
    offs := vector[int]()
    sum := 0
    b := 0
    while b <= 15:
        list_push(offs, sum)
        sum = sum + counts[(b)]
        b = b + 1
    i = 0
    while i < num_syms:
        l := lengths[(i)]
        if l != 0:
            pos := offs[(l)]
            offs[(l)] = pos + 1
            syms[(pos)] = i
        i = i + 1

fn _huff_decode(&src: vector[int], &rs: vector[int], &counts: vector[int], &syms: vector[int]) -> int:
    code := 0
    first := 0
    index := 0
    len_b := 1
    while len_b <= 15:
        bit := _br_read(src, rs, 1)
        code = code | bit
        cnt := counts[(len_b)]
        if code - cnt < first:
            return syms[(index + (code - first))]
        index = index + cnt
        first = (first + cnt) << 1
        code = code << 1
        len_b = len_b + 1
    return -1

fn _deflate_decode_block_huff(&src: vector[int], &rs: vector[int], &out: vector[int], &ll_cnt: vector[int], &ll_sym: vector[int], &d_cnt: vector[int], &d_sym: vector[int]) -> int:
    l_bases := [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    l_extra := [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    d_bases := [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    d_extra := [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    while 1 == 1:
        sym := _huff_decode(src, rs, ll_cnt, ll_sym)
        if sym < 0:
            return 0
        if sym < 256:
            list_push(out, sym)
        elif sym == 256:
            return 1
        else:
            li := sym - 257
            if li < 0 or li >= 29:
                return 0
            length := l_bases[(li)] + _br_read(src, rs, l_extra[(li)])
            dsym := _huff_decode(src, rs, d_cnt, d_sym)
            if dsym < 0 or dsym >= 30:
                return 0
            dist := d_bases[(dsym)] + _br_read(src, rs, d_extra[(dsym)])
            out_n := list_size(out)
            if dist <= 0 or dist > out_n:
                return 0
            k := 0
            while k < length:
                list_push(out, out[(list_size(out) - dist)])
                k = k + 1
    return 1

fn deflate_decompress_at(&src: vector[int], start_off: int, &consumed_out: vector[int]) -> vector[int]:
    out := vector[int]()
    rs := [start_off, 0, 0]
    src_len := list_size(src)
    bfinal := 0
    while bfinal == 0:
        bfinal = _br_read(src, rs, 1)
        btype := _br_read(src, rs, 2)
        if btype == 0:
            _br_align(rs)
            if rs[(0)] + 4 > src_len:
                return out
            ln := _cmp_read_u16_le(src, rs[(0)])
            nln := _cmp_read_u16_le(src, rs[(0)] + 2)
            rs[(0)] = rs[(0)] + 4
            if (ln ^ 65535) != nln or rs[(0)] + ln > src_len:
                return out
            i := 0
            while i < ln:
                list_push(out, src[(rs[(0)] + i)] & 255)
                i = i + 1
            rs[(0)] = rs[(0)] + ln
        elif btype == 1:
            ll_len := vector[int]()
            i := 0
            while i <= 143:
                list_push(ll_len, 8)
                i = i + 1
            while i <= 255:
                list_push(ll_len, 9)
                i = i + 1
            while i <= 279:
                list_push(ll_len, 7)
                i = i + 1
            while i <= 287:
                list_push(ll_len, 8)
                i = i + 1
            d_len := vector[int]()
            i = 0
            while i < 32:
                list_push(d_len, 5)
                i = i + 1
            ll_c := vector[int]()
            ll_s := vector[int]()
            d_c := vector[int]()
            d_s := vector[int]()
            _huff_build(ll_len, 288, ll_c, ll_s)
            _huff_build(d_len, 32, d_c, d_s)
            _deflate_decode_block_huff(src, rs, out, ll_c, ll_s, d_c, d_s)
        elif btype == 2:
            hlit := _br_read(src, rs, 5) + 257
            hdist := _br_read(src, rs, 5) + 1
            hclen := _br_read(src, rs, 4) + 4
            cl_order := [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
            cl_len := vector[int]()
            ci := 0
            while ci < 19:
                list_push(cl_len, 0)
                ci = ci + 1
            ci = 0
            while ci < hclen:
                cl_len[(cl_order[(ci)])] = _br_read(src, rs, 3)
                ci = ci + 1
            cl_c := vector[int]()
            cl_s := vector[int]()
            _huff_build(cl_len, 19, cl_c, cl_s)
            all_lens := vector[int]()
            tot := hlit + hdist
            while list_size(all_lens) < tot:
                cs := _huff_decode(src, rs, cl_c, cl_s)
                if cs < 0:
                    return out
                if cs < 16:
                    list_push(all_lens, cs)
                elif cs == 16:
                    if list_size(all_lens) == 0:
                        return out
                    prev := all_lens[(list_size(all_lens) - 1)]
                    rep := 3 + _br_read(src, rs, 2)
                    rk := 0
                    while rk < rep:
                        list_push(all_lens, prev)
                        rk = rk + 1
                elif cs == 17:
                    rep := 3 + _br_read(src, rs, 3)
                    rk := 0
                    while rk < rep:
                        list_push(all_lens, 0)
                        rk = rk + 1
                else:
                    rep := 11 + _br_read(src, rs, 7)
                    rk := 0
                    while rk < rep:
                        list_push(all_lens, 0)
                        rk = rk + 1
            ll_l := vector[int]()
            d_l := vector[int]()
            ki := 0
            while ki < hlit:
                list_push(ll_l, all_lens[(ki)])
                ki = ki + 1
            while ki < tot:
                list_push(d_l, all_lens[(ki)])
                ki = ki + 1
            ll_c := vector[int]()
            ll_s := vector[int]()
            d_c := vector[int]()
            d_s := vector[int]()
            _huff_build(ll_l, hlit, ll_c, ll_s)
            _huff_build(d_l, hdist, d_c, d_s)
            _deflate_decode_block_huff(src, rs, out, ll_c, ll_s, d_c, d_s)
        else:
            return out
    _br_align(rs)
    list_push(consumed_out, rs[(0)])
    return out

fn deflate_decompress(&src: vector[int]) -> vector[int]:
    c_out := vector[int]()
    return deflate_decompress_at(src, 0, c_out)

// --- RFC 1952 Gzip ---
fn gzip_compress(&data: vector[int]) -> vector[int]:
    out := [31, 139, 8, 0, 0, 0, 0, 0, 0, 255]
    def := deflate_compress(data)
    i := 0
    dn := list_size(def)
    while i < dn:
        list_push(out, def[(i)])
        i = i + 1
    _cmp_u32_le(out, crc32(data))
    _cmp_u32_le(out, list_size(data) & 4294967295)
    return out

fn gzip_compress_str(s: string) -> vector[int]:
    b := cmp_str_to_bytes(s)
    return gzip_compress(b)

fn gzip_decompress(&gz: vector[int]) -> vector[int]:
    n := list_size(gz)
    if n < 18:
        return vector[int]()
    if (gz[(0)] & 255) != 31 or (gz[(1)] & 255) != 139 or (gz[(2)] & 255) != 8:
        return vector[int]()
    flg := gz[(3)] & 255
    pos := 10
    if (flg & 4) != 0:
        if pos + 2 > n: return vector[int]()
        xlen := _cmp_read_u16_le(gz, pos)
        pos = pos + 2 + xlen
    if (flg & 8) != 0:
        while pos < n and gz[(pos)] != 0:
            pos = pos + 1
        pos = pos + 1
    if (flg & 16) != 0:
        while pos < n and gz[(pos)] != 0:
            pos = pos + 1
        pos = pos + 1
    if (flg & 2) != 0:
        pos = pos + 2
    if pos >= n - 8:
        return vector[int]()
    c_out := vector[int]()
    raw := deflate_decompress_at(gz, pos, c_out)
    exp_crc := _cmp_read_u32_le(gz, n - 8)
    exp_sz := _cmp_read_u32_le(gz, n - 4)
    if crc32(raw) != exp_crc or (list_size(raw) & 4294967295) != exp_sz:
        return vector[int]()
    return raw

fn gzip_decompress_str(&gz: vector[int]) -> string:
    raw := gzip_decompress(gz)
    return cmp_bytes_to_str(raw)

// --- RFC 1950 Zlib ---
fn zlib_compress(&data: vector[int]) -> vector[int]:
    out := [120, 156]
    def := deflate_compress(data)
    i := 0
    dn := list_size(def)
    while i < dn:
        list_push(out, def[(i)])
        i = i + 1
    _cmp_u32_be(out, adler32(data))
    return out

fn adler32_ptr(p: ptr, n: int) -> int:
    s1 := 1
    s2 := 0
    i := 0
    while i < n:
        s1 = (s1 + ptr_read_u8(ptr_add(p, i))) % 65521
        s2 = (s2 + s1) % 65521
        i = i + 1
    return (s2 * 65536) + s1

fn _pbw_push(obuf: ptr, &olen: int, &ocap: int, b: int):
    if olen >= ocap:
        ncap := ocap * 2
        nbuf := mem_realloc(obuf, ncap)
        if nbuf == null:
            return
        obuf = nbuf
        ocap = ncap
    ptr_write_u8(ptr_add(obuf, olen), b)
    olen = olen + 1

fn _pbw_bits(obuf: ptr, &olen: int, &ocap: int, &bbuf: int, &bcnt: int, val: int, nbits: int):
    bbuf = bbuf | (val << bcnt)
    bcnt = bcnt + nbits
    while bcnt >= 8:
        if olen >= ocap:
            ncap := ocap * 2
            nbuf := mem_realloc(obuf, ncap)
            if nbuf == null:
                break
            obuf = nbuf
            ocap = ncap
        ptr_write_u8(ptr_add(obuf, olen), bbuf & 255)
        olen = olen + 1
        bbuf = bbuf >> 8
        bcnt = bcnt - 8

fn _pbw_bits_rev(obuf: ptr, &olen: int, &ocap: int, &bbuf: int, &bcnt: int, code: int, nbits: int):
    rev := 0
    k := 0
    while k < nbits:
        if ((code >> k) & 1) != 0:
            rev = rev | (1 << (nbits - 1 - k))
        k = k + 1
    _pbw_bits(obuf, olen, ocap, bbuf, bcnt, rev, nbits)

fn _pdef_lit(obuf: ptr, &olen: int, &ocap: int, &bbuf: int, &bcnt: int, sym: int):
    if sym <= 143:
        _pbw_bits_rev(obuf, olen, ocap, bbuf, bcnt, 48 + sym, 8)
    elif sym <= 255:
        _pbw_bits_rev(obuf, olen, ocap, bbuf, bcnt, 400 + (sym - 144), 9)
    elif sym <= 279:
        _pbw_bits_rev(obuf, olen, ocap, bbuf, bcnt, sym - 256, 7)
    else:
        _pbw_bits_rev(obuf, olen, ocap, bbuf, bcnt, 192 + (sym - 280), 8)

fn _pdef_match(obuf: ptr, &olen: int, &ocap: int, &bbuf: int, &bcnt: int, len_v: int, dist_v: int):
    mut l_sym := 257
    mut l_extra := 0
    mut l_ebits := 0
    if len_v <= 10:
        l_sym = 254 + len_v
    elif len_v <= 18:
        l_sym = 265 + (len_v - 11) / 2
        l_ebits = 1
        l_extra = (len_v - 11) & 1
    elif len_v <= 34:
        l_sym = 269 + (len_v - 19) / 4
        l_ebits = 2
        l_extra = (len_v - 19) & 3
    elif len_v <= 66:
        l_sym = 273 + (len_v - 35) / 8
        l_ebits = 3
        l_extra = (len_v - 35) & 7
    elif len_v <= 130:
        l_sym = 277 + (len_v - 67) / 16
        l_ebits = 4
        l_extra = (len_v - 67) & 15
    elif len_v <= 257:
        l_sym = 281 + (len_v - 131) / 32
        l_ebits = 5
        l_extra = (len_v - 131) & 31
    else:
        l_sym = 285
    _pdef_lit(obuf, olen, ocap, bbuf, bcnt, l_sym)
    if l_ebits > 0:
        _pbw_bits(obuf, olen, ocap, bbuf, bcnt, l_extra, l_ebits)

    mut d_sym := 0
    mut d_extra := 0
    mut d_ebits := 0
    if dist_v <= 4:
        d_sym = dist_v - 1
    else:
        mut v := dist_v - 1
        mut msb := 0
        mut tmp := v
        while tmp > 1:
            tmp = tmp >> 1
            msb = msb + 1
        d_ebits = msb - 1
        d_sym = 2 * msb + ((v >> d_ebits) & 1)
        d_extra = v & ((1 << d_ebits) - 1)
    _pbw_bits_rev(obuf, olen, ocap, bbuf, bcnt, d_sym, 5)
    if d_ebits > 0:
        _pbw_bits(obuf, olen, ocap, bbuf, bcnt, d_extra, d_ebits)

// Zero-copy raw-pointer zlib compressor (returns mem_alloc buffer; caller frees).
fn zlib_compress_ptr(p: ptr, n: int, &out_len: int) -> ptr:
    out_len = 0
    if p == null or n <= 0:
        return null
    ocap := n + 64
    if ocap < 256:
        ocap = 256
    obuf := mem_alloc(ocap)
    if obuf == null:
        return null
    ptr_write_u8(obuf, 120)
    ptr_write_u8(ptr_add(obuf, 1), 156)
    olen := 2

    if n < 8:
        ptr_write_u8(ptr_add(obuf, olen), 1)
        ptr_write_u8(ptr_add(obuf, olen + 1), n & 255)
        ptr_write_u8(ptr_add(obuf, olen + 2), (n >> 8) & 255)
        nc := 65535 - n
        ptr_write_u8(ptr_add(obuf, olen + 3), nc & 255)
        ptr_write_u8(ptr_add(obuf, olen + 4), (nc >> 8) & 255)
        olen = olen + 5
        k := 0
        while k < n:
            ptr_write_u8(ptr_add(obuf, olen + k), ptr_read_u8(ptr_add(p, k)))
            k = k + 1
        olen = olen + n
    else:
        bbuf := 0
        bcnt := 0
        _pbw_bits(obuf, olen, ocap, bbuf, bcnt, 1, 1)
        _pbw_bits(obuf, olen, ocap, bbuf, bcnt, 1, 2)

        htab := mem_alloc(4096 * 4)
        hi := 0
        while hi < 4096:
            ptr_write_i32(ptr_add(htab, hi * 4), 0)
            hi = hi + 1

        i := 0
        while i < n:
            best_len := 0
            best_dist := 0
            if i + 3 <= n:
                b0 := ptr_read_u8(ptr_add(p, i))
                b1 := ptr_read_u8(ptr_add(p, i + 1))
                b2 := ptr_read_u8(ptr_add(p, i + 2))
                h := ((b0 * 131071) ^ (b1 * 8191) ^ b2) & 4095
                prev1 := ptr_read_i32(ptr_add(htab, h * 4))
                ptr_write_i32(ptr_add(htab, h * 4), i + 1)
                if prev1 > 0:
                    prev := prev1 - 1
                    dist := i - prev
                    if dist >= 1 and dist <= 32768:
                        max_l := n - i
                        if max_l > 258:
                            max_l = 258
                        ml := 0
                        while ml < max_l and ptr_read_u8(ptr_add(p, prev + ml)) == ptr_read_u8(ptr_add(p, i + ml)):
                            ml = ml + 1
                        if ml >= 3:
                            best_len = ml
                            best_dist = dist
            if best_len >= 3:
                _pdef_match(obuf, olen, ocap, bbuf, bcnt, best_len, best_dist)
                step := 1
                while step < best_len and i + step + 3 <= n:
                    s0 := ptr_read_u8(ptr_add(p, i + step))
                    s1 := ptr_read_u8(ptr_add(p, i + step + 1))
                    s2 := ptr_read_u8(ptr_add(p, i + step + 2))
                    hs := ((s0 * 131071) ^ (s1 * 8191) ^ s2) & 4095
                    ptr_write_i32(ptr_add(htab, hs * 4), i + step + 1)
                    step = step + 1
                i = i + best_len
            else:
                _pdef_lit(obuf, olen, ocap, bbuf, bcnt, ptr_read_u8(ptr_add(p, i)))
                i = i + 1

        mem_free(htab)
        _pdef_lit(obuf, olen, ocap, bbuf, bcnt, 256)
        if bcnt > 0:
            _pbw_push(obuf, olen, ocap, bbuf & 255)

    ad := adler32_ptr(p, n)
    _pbw_push(obuf, olen, ocap, (ad >> 24) & 255)
    _pbw_push(obuf, olen, ocap, (ad >> 16) & 255)
    _pbw_push(obuf, olen, ocap, (ad >> 8) & 255)
    _pbw_push(obuf, olen, ocap, ad & 255)
    out_len = olen
    return obuf

fn zlib_decompress(&zl: vector[int]) -> vector[int]:
    n := list_size(zl)
    if n < 6:
        return vector[int]()
    cmf := zl[(0)] & 255
    flg := zl[(1)] & 255
    if (cmf & 15) != 8 or ((cmf * 256 + flg) % 31) != 0:
        return vector[int]()
    pos := 2
    if (flg & 32) != 0:
        pos = pos + 4
    c_out := vector[int]()
    raw := deflate_decompress_at(zl, pos, c_out)
    exp_adl := _cmp_read_u32_be(zl, n - 4)
    if adler32(raw) != exp_adl:
        return vector[int]()
    return raw

fn _pbr_read(src_p: ptr, src_len: int, &spos: int, &bbuf: int, &bcnt: int, nbits: int) -> int:
    while bcnt < nbits:
        if spos >= src_len:
            return 0
        bbuf = bbuf | (ptr_read_u8(ptr_add(src_p, spos)) << bcnt)
        spos = spos + 1
        bcnt = bcnt + 8
    v := bbuf & ((1 << nbits) - 1)
    bbuf = bbuf >> nbits
    bcnt = bcnt - nbits
    return v

fn _phuff_decode(src_p: ptr, src_len: int, &spos: int, &bbuf: int, &bcnt: int, &counts: vector[int], &syms: vector[int]) -> int:
    mut code := 0
    mut first := 0
    mut index := 0
    mut length := 1
    while length <= 15:
        code = code | _pbr_read(src_p, src_len, spos, bbuf, bcnt, 1)
        cnt := counts[(length)]
        if code - cnt < first:
            return syms[(index + (code - first))]
        index = index + cnt
        first = (first + cnt) * 2
        code = code * 2
        length = length + 1
    return -1

fn _pdef_decode_block(src_p: ptr, src_len: int, &spos: int, &bbuf: int, &bcnt: int, dst_p: ptr, dst_cap: int, &dlen: int, &ll_cnt: vector[int], &ll_sym: vector[int], &d_cnt: vector[int], &d_sym: vector[int]) -> int:
    l_base := [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    l_extra := [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    d_base := [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    d_extra := [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    while 1 == 1:
        sym := _phuff_decode(src_p, src_len, spos, bbuf, bcnt, ll_cnt, ll_sym)
        if sym < 0:
            return -1
        if sym < 256:
            if dlen < dst_cap:
                ptr_write_u8(ptr_add(dst_p, dlen), sym)
                dlen = dlen + 1
        elif sym == 256:
            return 0
        else:
            li := sym - 257
            if li < 0 or li > 28:
                return -1
            mlen := l_base[(li)] + _pbr_read(src_p, src_len, spos, bbuf, bcnt, l_extra[(li)])
            dsym := _phuff_decode(src_p, src_len, spos, bbuf, bcnt, d_cnt, d_sym)
            if dsym < 0 or dsym > 29:
                return -1
            dist := d_base[(dsym)] + _pbr_read(src_p, src_len, spos, bbuf, bcnt, d_extra[(dsym)])
            mut k := 0
            while k < mlen:
                b := if dlen - dist >= 0: ptr_read_u8(ptr_add(dst_p, dlen - dist)) else: 0
                if dlen < dst_cap:
                    ptr_write_u8(ptr_add(dst_p, dlen), b)
                    dlen = dlen + 1
                k = k + 1
    return 0

// Zero-copy raw-pointer zlib decompressor (returns decompressed byte count, or -1 on error).
fn zlib_decompress_ptr(src_p: ptr, src_len: int, dst_p: ptr, dst_cap: int) -> int:
    if src_p == null or dst_p == null or src_len < 6:
        return -1
    cmf := ptr_read_u8(src_p)
    flg := ptr_read_u8(ptr_add(src_p, 1))
    if (cmf & 15) != 8 or ((cmf * 256 + flg) % 31) != 0:
        return -1
    mut spos := 2
    if (flg & 32) != 0:
        spos = spos + 4
    mut bbuf := 0
    mut bcnt := 0
    mut dlen := 0
    mut bfinal := 0
    while bfinal == 0:
        bfinal = _pbr_read(src_p, src_len, spos, bbuf, bcnt, 1)
        btype := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 2)
        if btype == 0:
            drop := bcnt & 7
            bbuf = bbuf >> drop
            bcnt = bcnt - drop
            while bcnt >= 8:
                spos = spos - 1
                bcnt = bcnt - 8
            bbuf = 0
            if spos + 4 > src_len:
                return -1
            ln := ptr_read_u8(ptr_add(src_p, spos)) | (ptr_read_u8(ptr_add(src_p, spos + 1)) << 8)
            nln := ptr_read_u8(ptr_add(src_p, spos + 2)) | (ptr_read_u8(ptr_add(src_p, spos + 3)) << 8)
            spos = spos + 4
            if (ln ^ 65535) != nln or spos + ln > src_len:
                return -1
            mut i := 0
            while i < ln:
                if dlen < dst_cap:
                    ptr_write_u8(ptr_add(dst_p, dlen), ptr_read_u8(ptr_add(src_p, spos + i)))
                    dlen = dlen + 1
                i = i + 1
            spos = spos + ln
        elif btype == 1:
            ll_len := vector[int]()
            mut i := 0
            while i <= 143:
                list_push(ll_len, 8)
                i = i + 1
            while i <= 255:
                list_push(ll_len, 9)
                i = i + 1
            while i <= 279:
                list_push(ll_len, 7)
                i = i + 1
            while i <= 287:
                list_push(ll_len, 8)
                i = i + 1
            d_len := vector[int]()
            i = 0
            while i < 32:
                list_push(d_len, 5)
                i = i + 1
            ll_c := vector[int](); ll_s := vector[int]()
            d_c := vector[int](); d_s := vector[int]()
            _huff_build(ll_len, 288, ll_c, ll_s)
            _huff_build(d_len, 32, d_c, d_s)
            if _pdef_decode_block(src_p, src_len, spos, bbuf, bcnt, dst_p, dst_cap, dlen, ll_c, ll_s, d_c, d_s) < 0:
                return -1
        elif btype == 2:
            hlit := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 5) + 257
            hdist := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 5) + 1
            hclen := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 4) + 4
            cl_ord := [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
            cl_lens := vector[int]()
            mut i := 0
            while i < 19:
                list_push(cl_lens, 0)
                i = i + 1
            i = 0
            while i < hclen:
                cl_lens[(cl_ord[(i)])] = _pbr_read(src_p, src_len, spos, bbuf, bcnt, 3)
                i = i + 1
            cl_c := vector[int](); cl_s := vector[int]()
            _huff_build(cl_lens, 19, cl_c, cl_s)
            all_lens := vector[int]()
            total_c := hlit + hdist
            while list_size(all_lens) < total_c:
                sym := _phuff_decode(src_p, src_len, spos, bbuf, bcnt, cl_c, cl_s)
                if sym < 0:
                    return -1
                if sym < 16:
                    list_push(all_lens, sym)
                elif sym == 16:
                    rep := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 2) + 3
                    prev := if list_size(all_lens) > 0: all_lens[(list_size(all_lens) - 1)] else: 0
                    mut r := 0
                    while r < rep:
                        list_push(all_lens, prev)
                        r = r + 1
                elif sym == 17:
                    rep := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 3) + 3
                    mut r := 0
                    while r < rep:
                        list_push(all_lens, 0)
                        r = r + 1
                else:
                    rep := _pbr_read(src_p, src_len, spos, bbuf, bcnt, 7) + 11
                    mut r := 0
                    while r < rep:
                        list_push(all_lens, 0)
                        r = r + 1
            ll_len := vector[int]()
            i = 0
            while i < hlit:
                list_push(ll_len, all_lens[(i)])
                i = i + 1
            d_len := vector[int]()
            i = 0
            while i < hdist:
                list_push(d_len, all_lens[(hlit + i)])
                i = i + 1
            ll_c := vector[int](); ll_s := vector[int]()
            d_c := vector[int](); d_s := vector[int]()
            _huff_build(ll_len, hlit, ll_c, ll_s)
            _huff_build(d_len, hdist, d_c, d_s)
            if _pdef_decode_block(src_p, src_len, spos, bbuf, bcnt, dst_p, dst_cap, dlen, ll_c, ll_s, d_c, d_s) < 0:
                return -1
        else:
            return -1
    return dlen

// --- RFC 8878 Zstandard Frame Codec (Magic 0xFD2FB528, RLE/Raw Blocks) ---
fn zstd_compress(&data: vector[int]) -> vector[int]:
    // Magic LE: 0x28 0xB5 0x2F 0xFD
    out := [40, 181, 47, 253]
    n := list_size(data)
    // Frame_Header_Descriptor: Single_Segment_flag=1 (0x20), FCS_Field_Size=2 (0x80 -> 4 bytes) => 0xA0
    list_push(out, 160)
    _cmp_u32_le(out, n & 4294967295)
    if n == 0:
        // Last_Block=1, Raw_Block (type=0), size=0 => 3 bytes: 1, 0, 0
        list_push(out, 1)
        list_push(out, 0)
        list_push(out, 0)
        return out
    off := 0
    while off < n:
        blk := n - off
        last_b := 1
        if blk > 131072:
            blk = 131072
            last_b = 0
        // Check uniform RLE run across entire block
        first_b := data[(off)] & 255
        is_rle := 1
        ri := 1
        while ri < blk:
            if (data[(off + ri)] & 255) != first_b:
                is_rle = 0
                ri = blk
            ri = ri + 1
        btype := 0
        if is_rle == 1:
            btype = 1
        hdr := last_b | (btype << 1) | (blk << 3)
        list_push(out, hdr & 255)
        list_push(out, (hdr >> 8) & 255)
        list_push(out, (hdr >> 16) & 255)
        if btype == 1:
            list_push(out, first_b)
        else:
            bi := 0
            while bi < blk:
                list_push(out, data[(off + bi)] & 255)
                bi = bi + 1
        off = off + blk
    return out

fn zstd_decompress(&zs: vector[int]) -> vector[int]:
    out := vector[int]()
    n := list_size(zs)
    if n < 8:
        return out
    if (zs[(0)] & 255) != 40 or (zs[(1)] & 255) != 181 or (zs[(2)] & 255) != 47 or (zs[(3)] & 255) != 253:
        return out
    fhd := zs[(4)] & 255
    pos := 5
    single_seg := (fhd >> 5) & 1
    if single_seg == 0:
        pos = pos + 1 // Window_Descriptor
    did_flg := fhd & 3
    if did_flg == 1: pos = pos + 1
    elif did_flg == 2: pos = pos + 2
    elif did_flg == 3: pos = pos + 4
    fcs_flg := (fhd >> 6) & 3
    if fcs_flg == 0 and single_seg == 1: pos = pos + 1
    elif fcs_flg == 1: pos = pos + 2
    elif fcs_flg == 2: pos = pos + 4
    elif fcs_flg == 3: pos = pos + 8

    last_blk := 0
    while last_blk == 0 and pos + 3 <= n:
        bh := (zs[(pos)] & 255) | ((zs[(pos + 1)] & 255) << 8) | ((zs[(pos + 2)] & 255) << 16)
        pos = pos + 3
        last_blk = bh & 1
        btype := (bh >> 1) & 3
        bsz := (bh >> 3) & 2097151
        if btype == 0:
            if pos + bsz > n:
                return out
            i := 0
            while i < bsz:
                list_push(out, zs[(pos + i)] & 255)
                i = i + 1
            pos = pos + bsz
        elif btype == 1:
            if pos >= n:
                return out
            rb := zs[(pos)] & 255
            pos = pos + 1
            i := 0
            while i < bsz:
                list_push(out, rb)
                i = i + 1
        else:
            return out
    return out

// --- RFC 7932 Brotli Stream Codec (WBITS=16 + Uncompressed Meta-Blocks + Trailing Empty Last Block) ---
fn brotli_compress(&data: vector[int]) -> vector[int]:
    out := vector[int]()
    state := [0, 0]
    // Stream header: WBITS = 16 -> single 0 bit
    _bw_push_bits(out, state, 0, 1)
    n := list_size(data)
    off := 0
    while off < n:
        blk := n - off
        if blk > 65536:
            blk = 65536
        // Non-last meta-block header: ISLAST=0 (1b), MNIBBLES=00 (2b => 4 nibbles), MLEN-1 (16b), ISUNCOMPRESSED=1 (1b)
        _bw_push_bits(out, state, 0, 1)
        _bw_push_bits(out, state, 0, 2)
        _bw_push_bits(out, state, blk - 1, 16)
        _bw_push_bits(out, state, 1, 1)
        _bw_flush(out, state)
        i := 0
        while i < blk:
            list_push(out, data[(off + i)] & 255)
            i = i + 1
        off = off + blk
    // Final terminating empty meta-block: ISLAST=1 (1b), ISLASTEMPTY=1 (1b)
    _bw_push_bits(out, state, 1, 1)
    _bw_push_bits(out, state, 1, 1)
    _bw_flush(out, state)
    return out

fn brotli_compress_str(s: string) -> vector[int]:
    raw := cmp_str_to_bytes(s)
    return brotli_compress(raw)

fn brotli_decompress(&br: vector[int]) -> vector[int]:
    out := vector[int]()
    n := list_size(br)
    if n == 0:
        return out
    rs := [0, 0, 0]
    wbit := _br_read(br, rs, 1)
    if wbit != 0:
        w3 := _br_read(br, rs, 3)
        if w3 == 0:
            _br_read(br, rs, 3)
    while rs[(0)] < n or rs[(2)] > 0:
        is_last := _br_read(br, rs, 1)
        if is_last == 1:
            is_empty := _br_read(br, rs, 1)
            if is_empty == 1:
                return out
        mnib := _br_read(br, rs, 2)
        if mnib == 3:
            _br_read(br, rs, 1)
            mskb := _br_read(br, rs, 2)
            if mskb > 0:
                mslen := _br_read(br, rs, mskb * 8) + 1
                _br_align(rs)
                rs[(0)] = rs[(0)] + mslen
            if is_last == 1:
                return out
        else:
            nbits := (mnib + 4) * 4
            mlen := _br_read(br, rs, nbits) + 1
            is_uncomp := 0
            if is_last == 0:
                is_uncomp = _br_read(br, rs, 1)
            if is_uncomp == 1:
                _br_align(rs)
                i := 0
                while i < mlen and rs[(0)] < n:
                    list_push(out, br[(rs[(0)])] & 255)
                    rs[(0)] = rs[(0)] + 1
                    i = i + 1
            else:
                return out
    return out

fn brotli_decompress_str(&br: vector[int]) -> string:
    raw := brotli_decompress(br)
    return cmp_bytes_to_str(raw)
