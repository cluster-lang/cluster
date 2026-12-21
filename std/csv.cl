// Cluster Standard Library: RFC 4180 CSV Parser & Writer (std/csv.cl)

import "std/strbuf.cl"

model CsvTable:
    headers: vector[string]
    rows: vector[vector[string]]

fn csv_parse_line(line: string, delim: int = 44) -> vector[string]:
    fields := vector[string]()
    n := string_length(line)
    i := 0
    cur_sb := strbuf_new(128)
    in_q := 0
    while i < n:
        b := byte_at(line, i) & 255
        if in_q == 1:
            if b == 34:
                if i + 1 < n and (byte_at(line, i + 1) & 255) == 34:
                    strbuf_push_char(cur_sb, 34)
                    i = i + 2
                else:
                    in_q = 0
                    i = i + 1
            else:
                strbuf_push_char(cur_sb, b)
                i = i + 1
        else:
            if b == 34 and cur_sb.len == 0:
                in_q = 1
                i = i + 1
            elif b == delim:
                list_push(fields, strbuf_finish(cur_sb))
                strbuf_clear(cur_sb)
                i = i + 1
            else:
                strbuf_push_char(cur_sb, b)
                i = i + 1
    list_push(fields, strbuf_take(cur_sb))
    return fields

fn csv_parse(text: string, delim: int = 44) -> vector[vector[string]]:
    rows := vector[vector[string]]()
    n := string_length(text)
    if n == 0:
        return rows
    i := 0
    if n >= 3 and (byte_at(text, 0) & 255) == 239 and (byte_at(text, 1) & 255) == 187 and (byte_at(text, 2) & 255) == 191:
        i = 3
    cur_row := vector[string]()
    cur_sb := strbuf_new(256)
    in_q := 0
    had_data := 0
    while i < n:
        b := byte_at(text, i) & 255
        if in_q == 1:
            if b == 34:
                if i + 1 < n and (byte_at(text, i + 1) & 255) == 34:
                    strbuf_push_char(cur_sb, 34)
                    i = i + 2
                else:
                    in_q = 0
                    i = i + 1
            else:
                strbuf_push_char(cur_sb, b)
                i = i + 1
            had_data = 1
        else:
            if b == 34 and cur_sb.len == 0:
                in_q = 1
                had_data = 1
                i = i + 1
            elif b == delim:
                list_push(cur_row, strbuf_finish(cur_sb))
                strbuf_clear(cur_sb)
                had_data = 1
                i = i + 1
            elif b == 13 or b == 10:
                if b == 13 and i + 1 < n and (byte_at(text, i + 1) & 255) == 10:
                    i = i + 2
                else:
                    i = i + 1
                list_push(cur_row, strbuf_finish(cur_sb))
                strbuf_clear(cur_sb)
                list_push(rows, cur_row)
                cur_row = vector[string]()
                had_data = 0
            else:
                strbuf_push_char(cur_sb, b)
                had_data = 1
                i = i + 1
    if had_data == 1 or list_size(cur_row) > 0:
        list_push(cur_row, strbuf_finish(cur_sb))
        list_push(rows, cur_row)
    strbuf_free(cur_sb)
    return rows

fn csv_parse_headers(text: string, delim: int = 44) -> CsvTable:
    tbl := CsvTable()
    tbl.headers = vector[string]()
    tbl.rows = vector[vector[string]]()
    all := csv_parse(text, delim)
    if list_size(all) == 0:
        return tbl
    tbl.headers = all[(0)]
    ri := 1
    while ri < list_size(all):
        list_push(tbl.rows, all[(ri)])
        ri = ri + 1
    return tbl

fn _csv_escape_field(s: string, delim: int) -> string:
    need_q := 0
    n := string_length(s)
    i := 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 34 or b == 10 or b == 13 or b == delim:
            need_q = 1
            i = n
        i = i + 1
    if need_q == 0:
        return s
    sb := strbuf_new(n + 8)
    strbuf_push_char(sb, 34)
    i = 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 34:
            strbuf_push(sb, "\"\"")
        else:
            strbuf_push_char(sb, b)
        i = i + 1
    strbuf_push_char(sb, 34)
    return strbuf_take(sb)

fn csv_get(tbl: CsvTable, row_idx: int, col_name: string, dflt: string = "") -> string:
    if row_idx < 0 or row_idx >= list_size(tbl.rows):
        return dflt
    ci := 0
    while ci < list_size(tbl.headers):
        if tbl.headers[(ci)] == col_name:
            r := tbl.rows[(row_idx)]
            if ci < list_size(r):
                return r[(ci)]
            return dflt
        ci = ci + 1
    return dflt

fn csv_stringify(&rows: vector[vector[string]], delim: int = 44) -> string:
    sb := strbuf_new(512)
    ri := 0
    while ri < list_size(rows):
        if ri > 0:
            strbuf_push_char(sb, 10)
        r := rows[(ri)]
        ci := 0
        while ci < list_size(r):
            if ci > 0:
                strbuf_push_char(sb, delim)
            strbuf_push(sb, _csv_escape_field(r[(ci)], delim))
            ci = ci + 1
        ri = ri + 1
    return strbuf_take(sb)
