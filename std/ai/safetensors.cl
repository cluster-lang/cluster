// Cluster Standard Library: SafeTensors Module (std::ai::safetensors)
// Pure SafeTensors Header & Weight Codec (F32, F16, BF16)

import "std/json.cl"
import "std/strbuf.cl"
import "std/binpack.cl"

const SAFETENSORS_MAGIC_LEN: int = 8

struct SafeTensorEntry:
    name: string
    dtype: string
    shape_dim0: int
    shape_dim1: int
    data_start: int
    data_end: int

fn is_safetensors_file(path: string) -> bool:
    flen := string_length(".safetensors")
    slen := string_length(path)
    if flen > slen:
        return false
    sub := substring(path, slen - flen, flen)
    return sub == ".safetensors"

fn safetensors_header_aligned(len: int) -> int:
    rem := (8 - ((8 + len) % 8)) % 8
    return len + rem

fn safetensors_dtype_size(dtype: string) -> int:
    if dtype == "F32" or dtype == "float32":
        return 4
    elif dtype == "F16" or dtype == "float16" or dtype == "BF16" or dtype == "bfloat16":
        return 2
    elif dtype == "I8" or dtype == "int8" or dtype == "U8" or dtype == "uint8":
        return 1
    return 4

fn safetensors_element_count(dim0: int, dim1: int) -> int:
    let mut d0: int = dim0
    if d0 <= 0:
        d0 = 1
    let mut d1: int = dim1
    if d1 <= 0:
        d1 = 1
    return d0 * d1

fn safetensors_byte_size(dim0: int, dim1: int, dtype: string) -> int:
    return safetensors_element_count(dim0, dim1) * safetensors_dtype_size(dtype)

// ============================================================================
// Day 9 (H6.3): Binary SafeTensors Save & Load (F32 Little-Endian Spec)
// Header: [u64_le json_len][JSON metadata][raw float32 little-endian payload]
// ============================================================================

model SafeTensorBlob:
    name: string
    rows: int
    cols: int
    data: vector[float]

fn _st_push_u64_le(&out: vector[int], v: int):
    let mut i: int = 0
    while i < 8:
        out.push((v >> (i * 8)) & 255)
        i = i + 1

fn _st_push_u32_le(&out: vector[int], v: int):
    out.push(v & 255)
    out.push((v >> 8) & 255)
    out.push((v >> 16) & 255)
    out.push((v >> 24) & 255)

fn _st_read_u64_le(&b: vector[int], off: int) -> int:
    let mut v: int = 0
    let mut i: int = 0
    while i < 8:
        v = v | ((b[off + i] & 255) << (i * 8))
        i = i + 1
    return v

fn _st_read_u32_le(&b: vector[int], off: int) -> int:
    return (b[off] & 255) | ((b[off + 1] & 255) << 8) | ((b[off + 2] & 255) << 16) | ((b[off + 3] & 255) << 24)

fn safetensors_encode_bytes(&blobs: vector[SafeTensorBlob]) -> vector[int]:
    q := chr(34)
    lb := chr(123)
    rb := chr(125)
    let mut hdr: string = lb
    let mut data_off: int = 0
    let mut i: int = 0
    while i < len(blobs):
        if i > 0: hdr = hdr + ","
        nbytes := len(blobs[i].data) * 4
        hdr = hdr + q + blobs[i].name + q + ":" + lb
        hdr = hdr + q + "dtype" + q + ":" + q + "F32" + q + ","
        hdr = hdr + q + "shape" + q + ":[" + str(blobs[i].rows) + "," + str(blobs[i].cols) + "],"
        hdr = hdr + q + "data_offsets" + q + ":[" + str(data_off) + "," + str(data_off + nbytes) + "]" + rb
        data_off = data_off + nbytes
        i = i + 1
    hdr = hdr + rb
    while (string_length(hdr) % 8) != 0:
        hdr = hdr + " "

    let out: vector[int] = []
    _st_push_u64_le(out, string_length(hdr))
    i = 0
    while i < string_length(hdr):
        out.push(byte_at(hdr, i) & 255)
        i = i + 1
    i = 0
    while i < len(blobs):
        let mut j: int = 0
        while j < len(blobs[i].data):
            _st_push_u32_le(out, bin_f32_to_bits(blobs[i].data[j]))
            j = j + 1
        i = i + 1
    return out

fn safetensors_save_binary(path: string, &blobs: vector[SafeTensorBlob]) -> int:
    raw := safetensors_encode_bytes(blobs)
    return file_write_bytes(path, raw)

fn safetensors_save_bf16(path: string, &blobs: vector[SafeTensorBlob]) -> int:
    let hdr: string = "{"
    let mut offset: int = 0
    let mut i: int = 0
    while i < len(blobs):
        if i > 0: hdr = hdr + ","
        n_el := len(blobs[i].data)
        b_len := n_el * 2
        end_off := offset + b_len
        hdr = hdr + "\"" + blobs[i].name + "\":{\"dtype\":\"BF16\",\"shape\":[" + to_text(blobs[i].rows) + "," + to_text(blobs[i].cols) + "],\"data_offsets\":[" + to_text(offset) + "," + to_text(end_off) + "]}"
        offset = end_off
        i = i + 1
    hdr = hdr + "}"
    while (string_length(hdr) % 8) != 0:
        hdr = hdr + " "
    bb := binbuf_new(8 + string_length(hdr) + offset + 16)
    binbuf_push_u64_le(&bb, string_length(hdr))
    i = 0
    while i < string_length(hdr):
        binbuf_push_u8(&bb, byte_at(hdr, i) & 255)
        i = i + 1
    i = 0
    while i < len(blobs):
        j := 0
        while j < len(blobs[i].data):
            f32_b := bin_f32_to_bits(blobs[i].data[j])
            bf16 := (f32_b >> 16) & 65535
            binbuf_push_u16_le(&bb, bf16)
            j = j + 1
        i = i + 1
    rc := binbuf_write_file(&bb, path)
    binbuf_free(bb)
    return rc

fn _st_bf16_to_float(u16: int) -> float:
    return bin_bits_to_f32((u16 & 65535) << 16)

fn safetensors_decode_bytes(&raw: vector[int]) -> vector[SafeTensorBlob]:
    let out: vector[SafeTensorBlob] = []
    if len(raw) < 10:
        return out
    hdr_len := _st_read_u64_le(raw, 0)
    if 8 + hdr_len > len(raw):
        return out
    hsb := strbuf_new(hdr_len + 4)
    let mut i: int = 0
    while i < hdr_len:
        strbuf_push_char(hsb, raw[8 + i] & 255)
        i = i + 1
    hdr_s := strbuf_take(hsb)
    data_base := 8 + hdr_len
    doc := json_parse(hdr_s)
    if doc.ok == 0 or doc.root < 0:
        return out
    i = 0
    en := list_size(doc.edge_parent)
    while i < en:
        if doc.edge_parent[i] == doc.root:
            nm := doc.edge_key[i]
            if nm != "__metadata__":
                ent := doc.edge_child[i]
                dt := doc.get_str(ent, "dtype", "F32")
                shp := doc.jget(ent, "shape")
                offs := doc.jget(ent, "data_offsets")
                let mut r: int = 1
                let mut c: int = 1
                if doc.arr_len(shp) >= 2:
                    r = doc.as_int(doc.at(shp, 0))
                    c = doc.as_int(doc.at(shp, 1))
                elif doc.arr_len(shp) == 1:
                    r = 1
                    c = doc.as_int(doc.at(shp, 0))
                s0 := doc.as_int(doc.at(offs, 0))
                s1 := doc.as_int(doc.at(offs, 1))
                let vec: vector[float] = []
                let mut p: int = data_base + s0
                end_p := data_base + s1
                if dt == "BF16" or dt == "bfloat16":
                    while p + 2 <= end_p and p + 2 <= len(raw):
                        u16 := (raw[p] & 255) | ((raw[p + 1] & 255) << 8)
                        vec.push(_st_bf16_to_float(u16))
                        p = p + 2
                elif dt == "F16" or dt == "float16":
                    while p + 2 <= end_p and p + 2 <= len(raw):
                        u16_2 := (raw[p] & 255) | ((raw[p + 1] & 255) << 8)
                        vec.push(bin_f16_bits_to_f32(u16_2))
                        p = p + 2
                else:
                    while p + 4 <= end_p and p + 4 <= len(raw):
                        bits := _st_read_u32_le(raw, p)
                        vec.push(bin_bits_to_f32(bits))
                        p = p + 4
                out.push(SafeTensorBlob(nm, r, c, vec))
        i = i + 1
    return out

fn safetensors_index_binbuf(&bb: BinBuf) -> vector[SafeTensorEntry]:
    let out: vector[SafeTensorEntry] = []
    if bb.buf == null or bb.len < 10:
        return out
    hdr_len := bin_read_u32_le(bb.buf, 0)
    if hdr_len <= 0 or 8 + hdr_len > bb.len:
        return out
    hsb := strbuf_new(hdr_len + 4)
    i := 0
    while i < hdr_len:
        strbuf_push_char(hsb, bin_read_u8(bb.buf, 8 + i))
        i = i + 1
    hdr_s := strbuf_take(hsb)
    data_base := 8 + hdr_len
    doc := json_parse(hdr_s)
    if doc.ok == 0 or doc.root < 0:
        return out
    i = 0
    en := list_size(doc.edge_parent)
    while i < en:
        if doc.edge_parent[i] == doc.root:
            nm := doc.edge_key[i]
            if nm != "__metadata__":
                ent := doc.edge_child[i]
                dt := doc.get_str(ent, "dtype", "F32")
                shp := doc.jget(ent, "shape")
                offs := doc.jget(ent, "data_offsets")
                let mut r: int = 1
                let mut c: int = 1
                if doc.arr_len(shp) >= 2:
                    r = doc.as_int(doc.at(shp, 0))
                    c = doc.as_int(doc.at(shp, 1))
                elif doc.arr_len(shp) == 1:
                    r = 1
                    c = doc.as_int(doc.at(shp, 0))
                s0 := doc.as_int(doc.at(offs, 0))
                s1 := doc.as_int(doc.at(offs, 1))
                out.push(SafeTensorEntry(nm, dt, r, c, data_base + s0, data_base + s1))
        i = i + 1
    return out

fn safetensors_decode_entry_binbuf(&bb: BinBuf, &ent: SafeTensorEntry) -> vector[float]:
    let vec: vector[float] = []
    if bb.buf == null:
        return vec
    let mut p: int = ent.data_start
    end_p := ent.data_end
    if end_p > bb.len:
        end_p = bb.len
    if ent.dtype == "BF16" or ent.dtype == "bfloat16":
        while p + 2 <= end_p:
            u16 := bin_read_u16_le(bb.buf, p)
            vec.push(_st_bf16_to_float(u16))
            p = p + 2
    elif ent.dtype == "F16" or ent.dtype == "float16":
        while p + 2 <= end_p:
            u16_2 := bin_read_u16_le(bb.buf, p)
            vec.push(bin_f16_bits_to_f32(u16_2))
            p = p + 2
    else:
        while p + 4 <= end_p:
            bits := bin_read_u32_le(bb.buf, p)
            vec.push(bin_bits_to_f32(bits))
            p = p + 4
    return vec

fn safetensors_load_file(path: string) -> vector[SafeTensorBlob]:
    bb := binbuf_from_file(path)
    if bb.buf == null or bb.len < 10:
        binbuf_free(bb)
        return vector[SafeTensorBlob]()
    raw := vector[int]()
    i := 0
    while i < bb.len:
        raw.push(bin_read_u8(bb.buf, i))
        i = i + 1
    binbuf_free(bb)
    return safetensors_decode_bytes(&raw)
