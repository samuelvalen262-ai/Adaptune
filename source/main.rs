//! adaptune-sense: sensor kejadian untuk daemon AdapTune (pengganti adaptune-wake, tanpa dependensi luar).
//!
//! Pakai:
//!   adaptune-sense <pid-daemon> <stall_us> <window_us> [berkas-uji]
//!   adaptune-sense --probe
//!
//! Sumber kejadian (yang tidak tersedia dilewati, bukan error):
//!   - PSI CPU      (/proc/pressure/cpu)     ambang dari argumen
//!   - PSI memori   (/proc/pressure/memory)  some 100 ms dalam 1 dtk
//!   - PSI I/O      (/proc/pressure/io)      some 150 ms dalam 1 dtk
//!   - uevent kernel (netlink) untuk subsistem power_supply (charger/baterai) dan thermal
//! Saat ada kejadian: alasan ditulis ke /dev/.adaptune/sense (cpu|mem|io|power|thermal), lalu daemon
//! dibangunkan dengan SIGWINCH. Tanpa kejadian, proses ini tidur di poll() (tanpa polling).
//! Kode keluar: 0 daemon sudah tiada, 1 tidak ada sumber, 2 poll gagal, 3 semua sumber mati, 64 argumen salah.

use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::os::raw::{c_int, c_short, c_uint};
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::io::AsRawFd;
use std::time::Instant;

const POLLIN: c_short = 0x001;
const POLLPRI: c_short = 0x002;
const POLLERR: c_short = 0x008;
const POLLHUP: c_short = 0x010;
const POLLNVAL: c_short = 0x020;
const SIGWINCH: c_int = 28;
const O_NONBLOCK: i32 = 0o4000;
const MSG_DONTWAIT: c_int = 0x40;
const REASON_FILE: &str = "/dev/.adaptune/sense";

#[repr(C)]
#[derive(Clone, Copy)]
struct PollFd {
    fd: c_int,
    events: c_short,
    revents: c_short,
}

#[repr(C)]
struct SockAddrNl {
    family: u16,
    pad: u16,
    pid: u32,
    groups: u32,
}

extern "C" {
    fn poll(fds: *mut PollFd, nfds: c_uint, timeout: c_int) -> c_int;
    fn kill(pid: c_int, sig: c_int) -> c_int;
    fn socket(domain: c_int, ty: c_int, protocol: c_int) -> c_int;
    fn bind(fd: c_int, addr: *const SockAddrNl, len: u32) -> c_int;
    fn recv(fd: c_int, buf: *mut u8, len: usize, flags: c_int) -> isize;
    fn close(fd: c_int) -> c_int;
}

#[derive(Clone, Copy, PartialEq)]
enum Src {
    Cpu,
    Mem,
    Io,
    Uevent,
}

struct Sources {
    files: Vec<File>,
    fds: Vec<PollFd>,
    srcs: Vec<Src>,
}

fn add_psi(s: &mut Sources, path: &str, src: Src, stall: u32, window: u32) -> bool {
    let mut f = match OpenOptions::new()
        .read(true)
        .write(true)
        .custom_flags(O_NONBLOCK)
        .open(path)
    {
        Ok(f) => f,
        Err(_) => return false,
    };
    let cmd = format!("some {} {}\0", stall, window);
    if f.write_all(cmd.as_bytes()).is_err() {
        return false;
    }
    s.fds.push(PollFd { fd: f.as_raw_fd(), events: POLLPRI, revents: 0 });
    s.srcs.push(src);
    s.files.push(f);
    true
}

fn add_uevent(s: &mut Sources) -> bool {
    unsafe {
        let fd = socket(16, 2 | 0o2000000, 15);
        if fd < 0 {
            return false;
        }
        let addr = SockAddrNl { family: 16, pad: 0, pid: 0, groups: 1 };
        if bind(fd, &addr, std::mem::size_of::<SockAddrNl>() as u32) < 0 {
            close(fd);
            return false;
        }
        s.fds.push(PollFd { fd, events: POLLIN, revents: 0 });
        s.srcs.push(Src::Uevent);
        true
    }
}

fn build(stall: u32, window: u32, test: Option<&str>) -> Sources {
    let mut s = Sources { files: Vec::new(), fds: Vec::new(), srcs: Vec::new() };
    if let Some(p) = test {
        if let Ok(f) = OpenOptions::new().read(true).write(true).custom_flags(O_NONBLOCK).open(p) {
            s.fds.push(PollFd { fd: f.as_raw_fd(), events: POLLIN, revents: 0 });
            s.srcs.push(Src::Cpu);
            s.files.push(f);
        }
        return s;
    }
    add_psi(&mut s, "/proc/pressure/cpu", Src::Cpu, stall, window);
    add_psi(&mut s, "/proc/pressure/memory", Src::Mem, 100_000, 1_000_000);
    add_psi(&mut s, "/proc/pressure/io", Src::Io, 150_000, 1_000_000);
    add_uevent(&mut s);
    s
}

fn classify(msg: &[u8]) -> Option<&'static str> {
    let mut r = None;
    for part in msg.split(|b| *b == 0) {
        if part == b"SUBSYSTEM=power_supply" {
            return Some("power");
        }
        if part == b"SUBSYSTEM=thermal" {
            r = Some("thermal");
        }
    }
    r
}

fn yn(b: bool) -> &'static str {
    if b {
        "ok"
    } else {
        "tidak"
    }
}

fn probe() {
    let s = build(50_000, 500_000, None);
    let has = |x: Src| s.srcs.contains(&x);
    println!(
        "cpu={} memory={} io={} uevent={}",
        yn(has(Src::Cpu)),
        yn(has(Src::Mem)),
        yn(has(Src::Io)),
        yn(has(Src::Uevent))
    );
    if s.srcs.is_empty() {
        std::process::exit(1);
    }
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    if a.len() >= 2 && a[1] == "--probe" {
        probe();
        return;
    }
    if a.len() < 4 {
        eprintln!("pakai: {} <pid> <stall_us> <window_us> [berkas-uji] | --probe", a[0]);
        std::process::exit(64);
    }
    let pid: i32 = a[1].parse().unwrap_or(0);
    let stall: u32 = a[2].parse().unwrap_or(0);
    let window: u32 = a[3].parse().unwrap_or(0);
    if pid <= 1 || stall == 0 || window < 500_000 || window > 10_000_000 || stall > window {
        eprintln!("argumen tidak valid");
        std::process::exit(64);
    }
    let test: Option<&str> = a.get(4).map(|x| x.as_str());
    let mut s = build(stall, window, test);
    if s.fds.is_empty() {
        std::process::exit(1);
    }

    let mut last: [Option<Instant>; 5] = [None; 5];
    let mut buf = [0u8; 8192];
    let mut tb = [0u8; 256];

    loop {
        let n = unsafe { poll(s.fds.as_mut_ptr(), s.fds.len() as c_uint, 5000) };
        if n < 0 {
            if std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            std::process::exit(2);
        }
        if n == 0 {
            if unsafe { kill(pid, 0) } != 0 {
                return;
            }
            continue;
        }
        let mut fire: Option<&'static str> = None;
        for i in 0..s.fds.len() {
            let re = s.fds[i].revents;
            if re == 0 {
                continue;
            }
            if re & (POLLERR | POLLHUP | POLLNVAL) != 0 {
                s.fds[i].fd = -1;
                continue;
            }
            if re & (POLLPRI | POLLIN) == 0 {
                continue;
            }
            let (reason, slot): (Option<&'static str>, usize) = match s.srcs[i] {
                Src::Cpu => {
                    if test.is_some() {
                        if let Some(f) = s.files.get_mut(0) {
                            while let Ok(k) = f.read(&mut tb) {
                                if k == 0 {
                                    break;
                                }
                            }
                        }
                    }
                    (Some("cpu"), 0)
                }
                Src::Mem => (Some("mem"), 1),
                Src::Io => (Some("io"), 2),
                Src::Uevent => {
                    let mut r: Option<&'static str> = None;
                    loop {
                        let m = unsafe { recv(s.fds[i].fd, buf.as_mut_ptr(), buf.len(), MSG_DONTWAIT) };
                        if m <= 0 {
                            break;
                        }
                        if let Some(x) = classify(&buf[..m as usize]) {
                            if r != Some("power") {
                                r = Some(x);
                            }
                        }
                    }
                    let slot = if r == Some("thermal") { 4 } else { 3 };
                    (r, slot)
                }
            };
            if let Some(r) = reason {
                let now = Instant::now();
                let gap: u128 = if slot >= 3 { 1000 } else { 150 };
                if last[slot].map_or(true, |t| now.duration_since(t).as_millis() >= gap) {
                    last[slot] = Some(now);
                    fire = Some(r);
                }
            }
        }
        if s.fds.iter().all(|p| p.fd < 0) {
            std::process::exit(3);
        }
        if let Some(r) = fire {
            let _ = fs::write(REASON_FILE, format!("{}\n", r));
            if unsafe { kill(pid, SIGWINCH) } != 0 {
                return;
            }
        }
    }
}
