{
  description = "WiiCompiled on NixOS: dev shell, local build and launch (Wayland)";

  # Registry alias: resolves to the nixpkgs this machine already uses.
  inputs.nixpkgs.url = "nixpkgs";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (pkgs) lib;

      # Shared libraries the *built game* loads at runtime. SDL3 (built here) dlopens
      # X11/Wayland/pipewire/pulse by soname, Dawn loads libvulkan, and the MPRIS
      # music-ducking path dlopens libdbus-1.so.3.
      runtimeLibs = with pkgs; [
        vulkan-loader
        libX11
        libXext
        libXcursor
        libXi
        libXfixes
        libXrandr
        libXrender
        libXinerama
        libXcomposite
        libXdamage
        libXScrnSaver
        libXtst
        libxcb
        libxkbcommon
        wayland
        libdrm
        libglvnd
        alsa-lib
        pipewire
        pulseaudio
        dbus
        libusb1
        zlib
        stdenv.cc.cc.lib
      ];

      # Host toolchain the Linux build path (Launcher/local-build.sh) needs. The
      # wayland/egl entries are what let aurora's vendored SDL3 build with Wayland
      # support at all - without them SDL reports SDL_WAYLAND: OFF and the game can
      # only run through XWayland.
      buildTools = with pkgs; [
        dotnet-sdk_8
        cmake
        ninja
        clang_20
        llvmPackages_20.bintools
        pkg-config
        git
        curl
        xz
        cacert
        zlib
        libglvnd
        vulkan-headers
        wayland-protocols
        wayland-scanner
      ];

      libPath = lib.makeLibraryPath runtimeLibs;

      # `nix run . [-- RetroRewind]` without entering the shell first. It only carries the
      # runtime environment; the launch itself stays in nix/play.sh, because dist/ and the
      # recorded Retro Rewind pack live in the checkout, not in the store.
      launcher = pkgs.writeShellApplication {
        name = "wiicompiled";
        runtimeInputs = buildTools ++ runtimeLibs;
        text = ''
          export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          if [ -d /run/opengl-driver/share/vulkan/icd.d ]; then
            icd_files=$(find /run/opengl-driver/share/vulkan/icd.d -maxdepth 1 -name '*.json' | sort | paste -sd: -)
            export VK_ICD_FILENAMES="$icd_files"
          fi
          play="$PWD/nix/play.sh"
          if [ ! -x "$play" ]; then
            echo "wiicompiled: run this from your WiiCompiled checkout (no nix/play.sh in $PWD)" >&2
            exit 1
          fi
          exec "$play" "$@"
        '';
      };
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = buildTools ++ runtimeLibs;
        shellHook = ''
          export DOTNET_CLI_TELEMETRY_OPTOUT=1
          export DOTNET_NOLOGO=1
          # nixpkgs ships CMake 4.x, which rejects deps still declaring cmake_minimum_required(<3.5).
          export CMAKE_POLICY_VERSION_MINIMUM=3.5
          # nix's wrappers strip -march=native; local-build.sh probes exactly that to pick
          # between the x86-64-v2 and v3 targets.
          export NIX_ENFORCE_NO_NATIVE=0
          # The product links glibc/libstdc++ from the store and dlopens the rest.
          export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          # NixOS keeps no libvulkan.so.1 in the default loader path.
          if [ -d /run/opengl-driver/share/vulkan/icd.d ]; then
            VK_ICD_FILENAMES=$(find /run/opengl-driver/share/vulkan/icd.d -maxdepth 1 -name '*.json' | sort | paste -sd: -)
            export VK_ICD_FILENAMES
          fi
          echo "WiiCompiled: ./nix/extract-disc.sh <disc image>   # once"
          echo "             ./nix/build.sh [--profile retro-rewind ...]"
          echo "             ./nix/play.sh [RetroRewind]"
          echo "             nix run . -- RetroRewind            # same, without the shell"
        '';
      };

      packages.${system}.default = launcher;

      apps.${system} = {
        default = {
          type = "app";
          program = "${launcher}/bin/wiicompiled";
          meta.description = "Launch a product built into ./dist (pass RetroRewind for the mod)";
        };
        play = {
          type = "app";
          program = "${launcher}/bin/wiicompiled";
          meta.description = "Launch a product built into ./dist (pass RetroRewind for the mod)";
        };
      };
    };
}
