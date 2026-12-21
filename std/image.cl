// Cluster Standard Library: Image Codecs - PPM, BMP & PNG (std/image)
// Zero-dependency image reader/writer for PPM (P6), BMP (24/32-bit), and PNG (filters 0-4, RGB/RGBA/Gray/Palette).

import "std/binpack.cl"
import "std/compress.cl"

model RgbImage:
    width: int
    height: int
    pixels: ptr
    n_bytes: int

fn _img_crc32(p: ptr, length: int) -> int:
    crc := 4294967295
    i := 0
    while i < length:
        b := ptr_read_u8(ptr_add(p, i))
        crc = (crc ^ b) & 4294967295
        bit := 0
        while bit < 8:
            if (crc & 1) == 1:
                // IEEE 802.3 reflected poly 0xEDB88320 = 3988292384
                crc = ((crc >> 1) & 2147483647) ^ 3988292384
            else:
                crc = (crc >> 1) & 2147483647
            bit = bit + 1
        i = i + 1
    return (crc ^ 4294967295) & 4294967295

fn _img_adler32(p: ptr, length: int) -> int:
    s1 := 1
    s2 := 0
    i := 0
    while i < length:
        s1 = (s1 + ptr_read_u8(ptr_add(p, i))) % 65521
        s2 = (s2 + s1) % 65521
        i = i + 1
    return ((s2 << 16) | s1) & 4294967295

fn _png_push_chunk(&out: BinBuf, ctype: string, data_ptr: ptr, data_len: int):
    binbuf_push_u32_be(out, data_len)
    cbuf := binbuf_new(data_len + 8)
    binbuf_push_str(cbuf, ctype)
    if data_len > 0 and data_ptr != null:
        binbuf_push_raw(cbuf, data_ptr, data_len)
    crc := _img_crc32(cbuf.buf, cbuf.len)
    binbuf_push_raw(out, cbuf.buf, cbuf.len)
    binbuf_push_u32_be(out, crc)
    binbuf_free(cbuf)

fn image_read_ppm(path: string) -> RgbImage:
    b := binbuf_from_file(path)
    if b.buf == null or b.len < 12:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    p := b.buf
    // Parse "P6\nW H\n255\n" skipping # comments
    if bin_read_u8(p, 0) != 80 or bin_read_u8(p, 1) != 54:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    pos := 2
    tokens := vector[int]()
    while pos < b.len and list_size(tokens) < 3:
        ch := bin_read_u8(p, pos)
        if ch == 35:
            while pos < b.len and bin_read_u8(p, pos) != 10:
                pos = pos + 1
            pos = pos + 1
        elif ch == 32 or ch == 10 or ch == 13 or ch == 9:
            pos = pos + 1
        else:
            val := 0
            while pos < b.len:
                d := bin_read_u8(p, pos)
                if d < 48 or d > 57:
                    break
                val = val * 10 + (d - 48)
                pos = pos + 1
            list_push(tokens, val)
    if pos < b.len:
        pos = pos + 1
    if list_size(tokens) < 3:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    w := tokens[(0)]
    h := tokens[(1)]
    need := w * h * 3
    if pos + need > b.len:
        need = b.len - pos
    px := mem_alloc(need + 4)
    mem_copy(px, ptr_add(p, pos), need)
    binbuf_free(b)
    return RgbImage(w, h, px, need)

fn image_free(&img: RgbImage):
    if img.pixels != null:
        mem_free(img.pixels)
        img.pixels = null
    img.width = 0
    img.height = 0
    img.n_bytes = 0

fn image_write_png_rgb(path: string, w: int, h: int, pixels: ptr) -> int:
    if w <= 0 or h <= 0 or pixels == null:
        return -1
    row_bytes := w * 3
    raw_len := h * (1 + row_bytes)
    raw := mem_alloc(raw_len + 8)
    y := 0
    while y < h:
        dst_row := ptr_add(raw, y * (1 + row_bytes))
        ptr_write_u8(dst_row, 0)
        mem_copy(ptr_add(dst_row, 1), ptr_add(pixels, y * row_bytes), row_bytes)
        y = y + 1

    zbuf := binbuf_new(raw_len + 256)
    // zlib header (CMF=0x78, FLG=0x01)
    binbuf_push_u8(zbuf, 120)
    binbuf_push_u8(zbuf, 1)
    off := 0
    while off < raw_len:
        blk := raw_len - off
        if blk > 65535:
            blk = 65535
        is_final := 0
        if off + blk == raw_len:
            is_final = 1
        binbuf_push_u8(zbuf, is_final)
        binbuf_push_u16_le(zbuf, blk)
        binbuf_push_u16_le(zbuf, blk ^ 65535)
        binbuf_push_raw(zbuf, ptr_add(raw, off), blk)
        off = off + blk
    adler := _img_adler32(raw, raw_len)
    binbuf_push_u32_be(zbuf, adler)
    mem_free(raw)

    png := binbuf_new(zbuf.len + 128)
    // PNG 8-byte signature
    binbuf_push_u8(png, 137)
    binbuf_push_u8(png, 80)
    binbuf_push_u8(png, 78)
    binbuf_push_u8(png, 71)
    binbuf_push_u8(png, 13)
    binbuf_push_u8(png, 10)
    binbuf_push_u8(png, 26)
    binbuf_push_u8(png, 10)

    ihdr := binbuf_new(16)
    binbuf_push_u32_be(ihdr, w)
    binbuf_push_u32_be(ihdr, h)
    binbuf_push_u8(ihdr, 8)
    binbuf_push_u8(ihdr, 2)
    binbuf_push_u8(ihdr, 0)
    binbuf_push_u8(ihdr, 0)
    binbuf_push_u8(ihdr, 0)
    _png_push_chunk(png, "IHDR", ihdr.buf, ihdr.len)
    binbuf_free(ihdr)

    _png_push_chunk(png, "IDAT", zbuf.buf, zbuf.len)
    binbuf_free(zbuf)
    _png_push_chunk(png, "IEND", null, 0)

    rc := binbuf_write_file(png, path)
    binbuf_free(png)
    return rc

fn image_ppm_to_png(ppm_path: string, png_path: string) -> int:
    img := image_read_ppm(ppm_path)
    if img.width <= 0 or img.height <= 0:
        image_free(img)
        return -1
    rc := image_write_png_rgb(png_path, img.width, img.height, img.pixels)
    image_free(img)
    return rc

fn _img_u32_be(p: ptr, off: int) -> int:
    b0 := bin_read_u8(p, off)
    b1 := bin_read_u8(p, off + 1)
    b2 := bin_read_u8(p, off + 2)
    b3 := bin_read_u8(p, off + 3)
    return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3

fn _img_paeth(a: int, b: int, c: int) -> int:
    p := a + b - c
    pa := p - a
    if pa < 0:
        pa = -pa
    pb := p - b
    if pb < 0:
        pb = -pb
    pc := p - c
    if pc < 0:
        pc = -pc
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

fn image_read_png(path: string) -> RgbImage:
    b := binbuf_from_file(path)
    if b.buf == null or b.len < 33:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    p := b.buf
    if bin_read_u8(p, 0) != 137 or bin_read_u8(p, 1) != 80 or bin_read_u8(p, 2) != 78 or bin_read_u8(p, 3) != 71:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)

    w := 0
    h := 0
    bit_depth := 8
    color_type := 2
    idat := vector[int]()
    plte := vector[int]()
    pos := 8
    while pos + 12 <= b.len:
        clen := _img_u32_be(p, pos)
        c0 := bin_read_u8(p, pos + 4)
        c1 := bin_read_u8(p, pos + 5)
        c2 := bin_read_u8(p, pos + 6)
        c3 := bin_read_u8(p, pos + 7)
        doff := pos + 8
        if doff + clen + 4 > b.len:
            break
        if c0 == 73 and c1 == 72 and c2 == 68 and c3 == 82:
            w = _img_u32_be(p, doff)
            h = _img_u32_be(p, doff + 4)
            bit_depth = bin_read_u8(p, doff + 8)
            color_type = bin_read_u8(p, doff + 9)
        elif c0 == 80 and c1 == 76 and c2 == 84 and c3 == 69:
            k := 0
            while k < clen:
                list_push(plte, bin_read_u8(p, doff + k))
                k = k + 1
        elif c0 == 73 and c1 == 68 and c2 == 65 and c3 == 84:
            k2 := 0
            while k2 < clen:
                list_push(idat, bin_read_u8(p, doff + k2))
                k2 = k2 + 1
        elif c0 == 73 and c1 == 69 and c2 == 78 and c3 == 68:
            break
        pos = doff + clen + 4
    binbuf_free(b)

    if w <= 0 or h <= 0 or bit_depth != 8 or list_size(idat) < 6:
        return RgbImage(0, 0, null, 0)

    raw := zlib_decompress(idat)
    if list_size(raw) == 0:
        zbody := vector[int]()
        zi := 2
        while zi < list_size(idat):
            list_push(zbody, idat[(zi)])
            zi = zi + 1
        raw = deflate_decompress(zbody)

    bpp := 3
    if color_type == 0 or color_type == 3:
        bpp = 1
    elif color_type == 4:
        bpp = 2
    elif color_type == 6:
        bpp = 4
    elif color_type != 2:
        return RgbImage(0, 0, null, 0)

    stride := w * bpp
    if list_size(raw) < h * (1 + stride):
        return RgbImage(0, 0, null, 0)

    recon := mem_alloc(h * stride + 4)
    y := 0
    while y < h:
        rin := y * (1 + stride)
        ftype := raw[(rin)]
        rout := y * stride
        x := 0
        while x < stride:
            filt := raw[(rin + 1 + x)]
            left := 0
            if x >= bpp:
                left = ptr_read_u8(ptr_add(recon, rout + x - bpp))
            up := 0
            if y > 0:
                up = ptr_read_u8(ptr_add(recon, (y - 1) * stride + x))
            upleft := 0
            if y > 0 and x >= bpp:
                upleft = ptr_read_u8(ptr_add(recon, (y - 1) * stride + x - bpp))
            val := filt
            if ftype == 1:
                val = filt + left
            elif ftype == 2:
                val = filt + up
            elif ftype == 3:
                val = filt + ((left + up) / 2)
            elif ftype == 4:
                val = filt + _img_paeth(left, up, upleft)
            ptr_write_u8(ptr_add(recon, rout + x), val & 255)
            x = x + 1
        y = y + 1

    out_bytes := w * h * 3
    px := mem_alloc(out_bytes + 4)
    py := 0
    while py < h:
        px_i := 0
        while px_i < w:
            sidx := py * stride + px_i * bpp
            didx := (py * w + px_i) * 3
            if color_type == 2 or color_type == 6:
                ptr_write_u8(ptr_add(px, didx), ptr_read_u8(ptr_add(recon, sidx)))
                ptr_write_u8(ptr_add(px, didx + 1), ptr_read_u8(ptr_add(recon, sidx + 1)))
                ptr_write_u8(ptr_add(px, didx + 2), ptr_read_u8(ptr_add(recon, sidx + 2)))
            elif color_type == 0 or color_type == 4:
                g := ptr_read_u8(ptr_add(recon, sidx))
                ptr_write_u8(ptr_add(px, didx), g)
                ptr_write_u8(ptr_add(px, didx + 1), g)
                ptr_write_u8(ptr_add(px, didx + 2), g)
            else:
                pi := ptr_read_u8(ptr_add(recon, sidx)) * 3
                if pi + 2 < list_size(plte):
                    ptr_write_u8(ptr_add(px, didx), plte[(pi)])
                    ptr_write_u8(ptr_add(px, didx + 1), plte[(pi + 1)])
                    ptr_write_u8(ptr_add(px, didx + 2), plte[(pi + 2)])
                else:
                    ptr_write_u8(ptr_add(px, didx), 0)
                    ptr_write_u8(ptr_add(px, didx + 1), 0)
                    ptr_write_u8(ptr_add(px, didx + 2), 0)
            px_i = px_i + 1
        py = py + 1
    mem_free(recon)
    return RgbImage(w, h, px, out_bytes)

fn image_read_bmp(path: string) -> RgbImage:
    b := binbuf_from_file(path)
    if b.buf == null or b.len < 54:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    p := b.buf
    if bin_read_u8(p, 0) != 66 or bin_read_u8(p, 1) != 77:
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    pix_off := bin_read_u32_le(p, 10)
    w := bin_read_i32_le(p, 18)
    h_raw := bin_read_i32_le(p, 22)
    top_down := 0
    h := h_raw
    if h_raw < 0:
        h = -h_raw
        top_down = 1
    bpp_bits := bin_read_u16_le(p, 28)
    if w <= 0 or h <= 0 or (bpp_bits != 24 and bpp_bits != 32):
        binbuf_free(b)
        return RgbImage(0, 0, null, 0)
    bypp := bpp_bits / 8
    row_stride := ((w * bypp + 3) / 4) * 4
    out_bytes := w * h * 3
    px := mem_alloc(out_bytes + 4)
    y := 0
    while y < h:
        sy := h - 1 - y
        if top_down == 1:
            sy = y
        roff := pix_off + sy * row_stride
        x := 0
        while x < w:
            sp := roff + x * bypp
            dp := (y * w + x) * 3
            if sp + 2 < b.len:
                ptr_write_u8(ptr_add(px, dp), bin_read_u8(p, sp + 2))
                ptr_write_u8(ptr_add(px, dp + 1), bin_read_u8(p, sp + 1))
                ptr_write_u8(ptr_add(px, dp + 2), bin_read_u8(p, sp))
            x = x + 1
        y = y + 1
    binbuf_free(b)
    return RgbImage(w, h, px, out_bytes)

fn image_write_png_compressed(path: string, w: int, h: int, pixels: ptr) -> int:
    if w <= 0 or h <= 0 or pixels == null:
        return -1
    row_bytes := w * 3
    raw := vector[int]()
    y := 0
    while y < h:
        list_push(raw, 0)
        x := 0
        base := y * row_bytes
        while x < row_bytes:
            list_push(raw, ptr_read_u8(ptr_add(pixels, base + x)))
            x = x + 1
        y = y + 1
    zdata := zlib_compress(raw)
    zbuf := binbuf_new(list_size(zdata) + 16)
    i := 0
    zn := list_size(zdata)
    while i < zn:
        binbuf_push_u8(zbuf, zdata[(i)])
        i = i + 1

    png := binbuf_new(zbuf.len + 128)
    binbuf_push_u8(png, 137)
    binbuf_push_u8(png, 80)
    binbuf_push_u8(png, 78)
    binbuf_push_u8(png, 71)
    binbuf_push_u8(png, 13)
    binbuf_push_u8(png, 10)
    binbuf_push_u8(png, 26)
    binbuf_push_u8(png, 10)

    ihdr := binbuf_new(16)
    binbuf_push_u32_be(ihdr, w)
    binbuf_push_u32_be(ihdr, h)
    binbuf_push_u8(ihdr, 8)
    binbuf_push_u8(ihdr, 2)
    binbuf_push_u8(ihdr, 0)
    binbuf_push_u8(ihdr, 0)
    binbuf_push_u8(ihdr, 0)
    _png_push_chunk(png, "IHDR", ihdr.buf, ihdr.len)
    binbuf_free(ihdr)
    _png_push_chunk(png, "IDAT", zbuf.buf, zbuf.len)
    binbuf_free(zbuf)
    _png_push_chunk(png, "IEND", null, 0)
    rc := binbuf_write_file(png, path)
    binbuf_free(png)
    return rc
