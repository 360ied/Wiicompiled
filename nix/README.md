# WiiCompiled on NixOS (Wayland)

NixOS has no FHS `/usr/lib`, no system `dotnet`/`cmake`/`clang`, and no `libvulkan.so.1`
in the default loader path, so the project's Linux build path needs a shell that provides
them. That is all this is: one dev shell, three scripts.

```sh
nix develop                        # clang 20, cmake, ninja, dotnet 8, pkg-config + runtime libs

./nix/extract-disc.sh ~/mkw.wbfs   # once: -> Assets/main.dol, Assets/StaticR.rel, Assets/DATA
./nix/build.sh                     # -> dist/WiiCompiled
./nix/build.sh --profile retro-rewind \
    --retro-rewind-package-dir ~/.local/share/dolphin-emu/Load/Riivolution/WheelWizard/RetroRewind6 \
    --retro-wfc-offline-dir "$PWD/PulsarPacks/retro-wfc"      # -> dist/RetroRewind
./nix/play.sh                      # or: ./nix/play.sh RetroRewind

nix run .                          # same launch, without entering the shell first
nix run . -- RetroRewind
```

Your own clean PAL (`RMCP01`), NTSC-U (`RMCE01`) or NTSC-J (`RMCJ01`) disc image is
required; nothing here contains or downloads game data. Retro Rewind's online payload is
optional (`curl -fsSL "https://rwfc.net/api/wfc/payload?g=RMCED00" -o
PulsarPacks/retro-wfc/binary/payload.RMCED00.bin`, or pass `--skip-retro-wfc-payload`).

## What the shell actually has to fix

- **Wayland.** aurora vendors SDL3, and its Wayland check needs the `egl` pkg-config module
  plus `wayland-scanner`; without both, SDL reports `SDL_WAYLAND: OFF` and the game can only
  run through XWayland. `nix/play.sh` also sets `SDL_VIDEODRIVER=wayland`, because SDL3
  prefers X11 when both are available (`SDL_VIDEODRIVER=x11` overrides).
- **CMake 4.** nixpkgs ships CMake 4.x, which refuses third-party deps that still declare
  `cmake_minimum_required(<3.5)`; hence `CMAKE_POLICY_VERSION_MINIMUM=3.5`.
- **`-march=native`.** nix's compiler wrappers strip it, and `local-build.sh` probes exactly
  that to choose between x86-64-v2 and v3, so `NIX_ENFORCE_NO_NATIVE=0`.
- **Runtime libraries.** The product links glibc/libstdc++ from the store and dlopens the
  rest (`vulkan-loader`, X11/wayland/xkbcommon, pipewire/pulse/alsa, `libdbus-1` for MPRIS
  music ducking), so the shell exports `LD_LIBRARY_PATH` and `VK_ICD_FILENAMES` from
  `/run/opengl-driver` (`hardware.graphics.enable = true` on the host provides the ICDs).
- **Config.** `nix/play.sh` adds `[paths] dvd_root` (and `retro_rewind_root` for the modded
  product) to `~/.local/share/WiiCompiled/Config.toml` if they are not set yet.

Dawn is **not** built from source: aurora's `auto` provider downloads the pinned prebuilt
`dawn-linux-x86_64.tar.gz`, which is the difference between a ~30 minute and a ~4 hour
first build. Everything else aurora needs is fetched or built as static libraries.

## Input

Dolphin's input configuration is not read. Press **F10** in game: pick a device per port (a
gamepad or the keyboard) and bind the 12 buttons and 10 axes. The keyboard device stores up to
two keys per control (either one works) in `~/.local/share/WiiCompiled/keyboard_bindings.dat`; the overlay also has
*Advanced: Dolphin expressions* if you want Dolphin-style expressions on top.
