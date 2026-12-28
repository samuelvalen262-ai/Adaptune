# ⚡ AdapTune v7.18.1

![Version](https://img.shields.io/badge/version-v7.18.1-2ea44f?style=for-the-badge)
![Root](https://img.shields.io/badge/Magisk%20%7C%20KernelSU%20%7C%20APatch-0b7285?style=for-the-badge)
![ABI](https://img.shields.io/badge/arm64%20%7C%20arm32-f08c00?style=for-the-badge)
![Release](https://img.shields.io/badge/release-stable-2ea44f?style=for-the-badge)

Adaptive real-time tuning for Android. AdapTune watches CPU load and frame rate, raises performance when you need it, and lowers it when you don't. It runs in the background with a minimal RAM footprint. 🪶

---

## 🚀 Features

- 🧠 **Adaptive tuning**: adjusts CPU performance to load and frame rate
- 🪶 **Low memory use**: lightweight daemon
- 🔋 **Charge control** (optional): needs a supported charging node
- 🧹 **Cleanup and diagnostics**: `doctor`, `selftest`, `verify`
- 🌐 **TCP congestion control** (optional): choose from what your kernel supports
- 🛡️ **CLI firewall** (optional)
- 🖥️ **Multilingual WebUI**
- ✅ **SHA-256 integrity check**: enters safe mode on mismatch
- 📦 **arm64 and arm32** binaries

---

## 🧩 Built with

![Shell](https://img.shields.io/badge/Shell-4eaa25?style=flat-square&logo=gnubash&logoColor=white)
![C](https://img.shields.io/badge/C-00599C?style=flat-square&logo=c&logoColor=white)
![C++](https://img.shields.io/badge/C++-f34b7d?style=flat-square&logo=cplusplus&logoColor=white)
![Rust](https://img.shields.io/badge/Rust-dea584?style=flat-square&logo=rust&logoColor=black)
![Zig](https://img.shields.io/badge/Zig-f7a41d?style=flat-square&logo=zig&logoColor=black)
![Lua](https://img.shields.io/badge/Lua-2c2d72?style=flat-square&logo=lua&logoColor=white)

| Language | Used for |
|---|---|
| Shell | Daemon logic, CLI, installer |
| C / C++ | Low-level helpers and native binaries |
| Rust | Performance-critical components |
| Zig | Small native tools |
| Lua | Scripting and configuration logic |

---

## 🛠️ Changes in v7.18.1

Audit fixes only. Tuning and prediction behavior is unchanged.

```diff
+ Config files are no longer executed as scripts
+ Corrupt sensor or config values are handled safely
+ No crash on invalid CPU frequency values
+ Fixed frame reading
+ Minor fixes
```

> [!IMPORTANT]
> The config fix is security-related. Update if you are on v7.18.0.

---

## 📥 Install

1. Download `adaptune-v7.18.1-full.zip` from **Assets**.
2. Magisk / KernelSU / APatch → **Install from storage** → select the ZIP.
3. Reboot.
4. Check status:

```sh
su -c 'sh /data/adb/modules/adaptune/lib/command_line.sh doctor'
```

---

## 🔐 Checksum

```
SHA-256: <paste sha256sum output>
```

---

## 🐞 Bug reports

Open an **Issue** with your device model, Android version, and root manager. Attach `audit.txt` if you have it. 💬

> [!WARNING]
> Modules that change system settings carry risk. Back up important data and know how to disable modules from recovery.
