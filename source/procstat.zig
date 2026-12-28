// adaptune-procstat: membaca tick CPU kumulatif (utime + stime) semua proses dari /proc/<pid>/stat.
// Keluaran identik dengan fungsi tops() di lib/realtime_monitor.sh:  "PR <pid> <tick>"  (hanya tick > 0).
// Hanya MEMBACA, tanpa alokasi memori, tanpa pustaka C, tanpa std.fmt/std.fs (API-nya sering berubah antarversi Zig).
// Yang dipakai hanya pemanggilan sistem Linux dasar lewat std.os.linux.
const std = @import("std");
const linux = std.os.linux;

var dents: [16384]u8 = undefined;
var out: [32768]u8 = undefined;
var out_len: usize = 0;
var sbuf: [1024]u8 = undefined;
var pbuf: [40:0]u8 = undefined;

fn isErr(r: usize) bool {
    return r > std.math.maxInt(usize) - 4095;
}

fn flush() void {
    var off: usize = 0;
    while (off < out_len) {
        const r = linux.write(1, out[off..].ptr, out_len - off);
        if (isErr(r) or r == 0) break;
        off += r;
    }
    out_len = 0;
}

fn put(s: []const u8) void {
    if (out_len + s.len > out.len) flush();
    for (s) |c| {
        out[out_len] = c;
        out_len += 1;
    }
}

fn putNum(v: u64) void {
    var tmp: [20]u8 = undefined;
    var n: usize = 0;
    var x = v;
    if (x == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (x > 0) : (x /= 10) {
        tmp[n] = '0' + @as(u8, @intCast(x % 10));
        n += 1;
    }
    var i: usize = n;
    while (i > 0) {
        i -= 1;
        put(tmp[i .. i + 1]);
    }
}

fn openRead(path: [*:0]const u8) usize {
    const at_fdcwd: usize = @bitCast(@as(isize, -100));
    return linux.syscall4(.openat, at_fdcwd, @intFromPtr(path), 0, 0);
}

fn onePid(nm: []const u8) void {
    var n: usize = 0;
    for ("/proc/") |c| {
        pbuf[n] = c;
        n += 1;
    }
    for (nm) |c| {
        pbuf[n] = c;
        n += 1;
    }
    for ("/stat") |c| {
        pbuf[n] = c;
        n += 1;
    }
    pbuf[n] = 0;
    const fd = openRead(&pbuf);
    if (isErr(fd)) return;
    const fdi: i32 = @intCast(fd);
    const r = linux.read(fdi, &sbuf, sbuf.len);
    _ = linux.close(fdi);
    if (isErr(r) or r == 0) return;

    var rp: usize = r;
    var found = false;
    while (rp > 0) {
        rp -= 1;
        if (sbuf[rp] == ')') {
            found = true;
            break;
        }
    }
    if (!found) return;

    var idx: usize = rp + 1;
    var field: usize = 0;
    var ut: u64 = 0;
    var st: u64 = 0;
    while (idx < r) {
        while (idx < r and sbuf[idx] == ' ') idx += 1;
        if (idx >= r) break;
        const start = idx;
        while (idx < r and sbuf[idx] != ' ') idx += 1;
        if (field == 11 or field == 12) {
            var v: u64 = 0;
            var j = start;
            while (j < idx) : (j += 1) {
                const c = sbuf[j];
                if (c < '0' or c > '9') break;
                v = v * 10 + (c - '0');
            }
            if (field == 11) ut = v else st = v;
            if (field == 12) break;
        }
        field += 1;
    }
    const t = ut + st;
    if (t == 0) return;
    put("PR ");
    put(nm);
    put(" ");
    putNum(t);
    put("\n");
}

fn entry(nm: []const u8) void {
    var len: usize = 0;
    while (len < nm.len and nm[len] != 0) : (len += 1) {}
    if (len == 0 or len > 10) return;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        if (nm[i] < '0' or nm[i] > '9') return;
    }
    onePid(nm[0..len]);
}

pub fn main() void {
    const dfd = openRead("/proc");
    if (isErr(dfd)) return;
    const dirfd: i32 = @intCast(dfd);
    while (true) {
        const n = linux.getdents64(dirfd, &dents, dents.len);
        if (isErr(n) or n == 0) break;
        var pos: usize = 0;
        while (pos + 19 < n) {
            const reclen: usize = @as(usize, dents[pos + 16]) | (@as(usize, dents[pos + 17]) << 8);
            if (reclen == 0 or pos + reclen > n) break;
            entry(dents[pos + 19 .. pos + reclen]);
            pos += reclen;
        }
    }
    _ = linux.close(dirfd);
    flush();
}
