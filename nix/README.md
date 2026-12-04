# Running / building WiiCompiled on NixOS

NixOS has no FHS `/usr/lib`, no system `dotnet`/`cmake`/`clang`, and no
`libvulkan.so.1` in the default loader path, so neither the official AppImage nor a
plain `./Launcher/local-build.sh` works out of the box. These files make the
*source* Linux path work with a nix dev shell.

Owning a clean PAL (`RMCP01`), NTSC-U (`RMCE01`) or NTSC-J (`RMCJ01`) disc image is
still required - nothing here ships or downloads game data.

## One-time setup

```sh
nix develop                      # dev shell: clang 20, cmake, ninja, dotnet 8, pkg-config
nix/extract-disc.sh ~/dump.wbfs  # -> Assets/main.dol + Assets/StaticR.rel (verified against projects/*/recomp.yml)
nix/build.sh                     # translate + compile into ./dist
nix/play.sh                      # launch ./dist/WiiCompiled
```

`nix/extract-disc.sh` uses `nodtool` if it is on `PATH`, otherwise `dolphin-tool`
(from `nixpkgs#dolphin-emu`, which the script prints a hint for if neither exists).
Only the two files the translator needs are kept; the rest of the disc is discarded.

`nix/build.sh` is a thin wrapper around `Launcher/local-build.sh` that pins
`--cc clang --cxx clang++`, defaults `--output-dir` to `./dist`, and forwards any
extra flags (`--profile retro-rewind`, `--parallel N`, `--force-clean-build`, ...).
`nix run . -- <disc>` does extract + build + launch in one go, `nix run .#play` only
launches an existing build.

## What the flake deliberately does and does not do

- **Dawn is not built from source.** aurora's `auto` provider resolves to `package`
  on `linux-x86_64` and downloads the pinned prebuilt
  `dawn-linux-x86_64.tar.gz` from `encounter/dawn`. That is the difference between a
  ~1 hour and a ~4 hour first build (Dawn + tint + depot_tools deps).
- **SDL3, abseil, fmt, xxHash, libpng, freetype, sqlite, zstd, nod are built by
  the project itself** as static libraries, because the shell deliberately does not
  put nixpkgs versions of them on `CMAKE_PREFIX_PATH`. Mixing nixpkgs static archives
  with the prebuilt Dawn package only buys ABI surprises for no benefit.
- `CMAKE_POLICY_VERSION_MINIMUM=3.5` is exported because nixpkgs ships CMake 4.x,
  which refuses third-party deps that still declare `cmake_minimum_required(<3.5)`.
- clang is 20, not the 18 in this nixpkgs: clang 18 cannot parse libstdc++ 16 headers
  (`__normal_iterator` incomplete type), which breaks even a `std::vector` TU.
- The vendored zlib-ng is built as a **shared** library, so the linker records
  `native-build/_deps/zlib-build` in the product's `RUNPATH` and it dies the moment that
  tree is deleted. `nix/publish-rpath.sh` (run automatically at the end of
  `nix/build.sh`) copies such in-tree libraries into `dist/` and rewrites `RUNPATH` to
  `$ORIGIN` plus the permanent `/nix/store` entries, so `dist/` stays runnable on its own.
  You can re-run it by hand:
  `nix shell nixpkgs#patchelf nixpkgs#zlib -c bash nix/publish-rpath.sh dist`.
- `NIX_ENFORCE_NO_NATIVE=0` is exported because nix's compiler wrappers otherwise
  strip `-march=native`, which is exactly what `local-build.sh` probes to choose the
  `x86-64-v3` target. Without it every build silently falls back to `x86-64-v2`
  ("This CPU does not support x86-64-v3; building for x86-64-v2").

## Runtime on NixOS

The resulting executable links glibc/libstdc++ from the nix store and dynamically
loads the graphics/audio/input stack, so it needs an environment the way the dev
shell sets it up:

- `LD_LIBRARY_PATH` with `vulkan-loader`, `libX11`/`libXext`/`libXcursor`/`libXi`/
  `libXrandr`, `libxkbcommon`, `wayland`, `libdrm`, `alsa-lib`, `pipewire`,
  `pulseaudio`, `dbus` (its MPRIS music-ducking path `dlopen`s `libdbus-1.so.3` by
  soname) and `stdenv.cc.cc.lib`.
- `VK_ICD_FILENAMES` pointing at `/run/opengl-driver/share/vulkan/icd.d/*.json`
  (needs `hardware.graphics.enable = true` for the Mesa drivers).
- A Wayland or X11 session; `SDL_AUDIODRIVER=pipewire` is the launcher default.
- `Assets/DATA` (the extracted disc filesystem) and `[paths] dvd_root` in
  `~/.local/share/WiiCompiled/Config.toml`. Without it the game stops with
  `[dvd] ERROR: No DVD root is configured` before reaching the title screen.
  `nix/play.sh` sets `dvd_root` itself when it is still unset.

Hence `nix/play.sh`, or `nix develop --command nix/play.sh`, or `nix run .#play`.

## Notes

- `flake.nix` pins nixpkgs via the registry alias, so `flake.lock` records the exact
  nixpkgs revision that was resolved on this machine.
- The first build needs network access (NuGet, GitHub release assets, and the
  FetchContent sources above). Everything lands in `./generated`, `./build`,
  `./native-build` and `./dist`; `--force-clean-build` discards the reusable caches.
- Disk: allow ~20 GB during the build, ~5 GB for the finished product.
- This is a local addition to an upstream checkout - it is not part of the project
  and nothing in `nix/` is required by the Windows/macOS/Linux release builds.
