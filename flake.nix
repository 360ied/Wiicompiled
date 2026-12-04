{
  description = "WiiCompiled (Mario Kart Wii static recompilation) - NixOS dev shell, local build and launcher";

  # Reuse the nixpkgs the system is already pinned to (registry alias), so a dev shell
  # resolves from the local store/substituters instead of fetching a second nixpkgs.
  inputs.nixpkgs.url = "nixpkgs";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = pkgs.lib;

      # Libraries the *built game* loads at runtime. SDL3/Dawn/tint/absl are statically
      # linked by aurora (vendored/prebuilt), but SDL3 links these dynamically and the
      # MPRIS music-ducking path dlopens libdbus-1.so.3 by soname. Vulkan is loaded
      # through the loader (libvulkan.so.1) which then reads the Mesa ICDs from
      # /run/opengl-driver (provided by NixOS hardware.graphics.enable).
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
        alsa-lib
        pipewire
        pulseaudio
        dbus
        libusb1
        zlib
        stdenv.cc.cc.lib
      ];

      # Host-side toolchain + headers the Linux build path (Launcher/local-build.sh)
      # probes for. Deliberately NOT adding sdl3/abseil-cpp/fmt/xxHash/libpng/
      # freetype/sqlite/zstd: aurora vendors (static) or downloads prebuilt versions of
      # those, and mixing nixpkgs static archives with the prebuilt Dawn package only
      # buys ABI surprises. zlib is only a convenience entry here: the vendored zlib-ng is
      # built as a shared library, so nix/publish-rpath.sh bundles it into dist/ and adds
      # $ORIGIN to RUNPATH; having nixpkgs zlib around also keeps the library available
      # if the build tree is ever cleaned before a relink.
      buildInputs = with pkgs; [
        dotnet-sdk_8
        cmake
        ninja
        clang_20
        llvmPackages_20.bintools
        pkg-config
        patchelf
        git
        curl
        xz
        cacert
        zlib
        vulkan-headers
        wayland-protocols
      ];

      libPath = lib.makeLibraryPath runtimeLibs;

      commonShellHook = ''
        export DOTNET_CLI_TELEMETRY_OPTOUT=1
        export DOTNET_NOLOGO=1
        export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
        # nixpkgs ships CMake 4.x, which rejects third-party deps still declaring
        # cmake_minimum_required(<3.5). Treat those as 3.5 instead of failing.
        export CMAKE_POLICY_VERSION_MINIMUM=3.5
        # nix wraps the compilers with -DNIX_ENFORCE_NO_NATIVE, which strips
        # -march=native. local-build.sh probes exactly that to decide between the
        # x86-64-v2 and v3 targets, so without this it silently builds v2 everywhere.
        export NIX_ENFORCE_NO_NATIVE=0
        # local-build.sh links against the host's C/C++ runtimes and startup objects.
        export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        # NixOS has no libvulkan.so.1 in the default loader path.
        if [ -d /run/opengl-driver/share/vulkan/icd.d ]; then
          export VK_ICD_FILENAMES="$(ls /run/opengl-driver/share/vulkan/icd.d/*.json | tr '\n' ':')"
          export VK_ICD_FILENAMES="''${VK_ICD_FILENAMES%:}"
        fi
      '';
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = buildInputs ++ runtimeLibs;
        shellHook = commonShellHook + ''
          echo "WiiCompiled dev shell"
          echo "  nix/extract-disc.sh <disc image>   # WBFS/ISO/RVZ -> Assets/main.dol + Assets/StaticR.rel"
          echo "  nix/build.sh [--profile base]      # translate + compile into ./dist"
          echo "  nix/play.sh                        # launch ./dist/WiiCompiled"
        '';
      };

      # `nix run . -- <disc image>` extracts, builds and launches in one shell.
      # `nix run .#play` only launches an already-built ./dist/WiiCompiled.
      packages.${system}.default = pkgs.writeShellApplication {
        name = "wiicompiled";
        runtimeInputs = buildInputs ++ runtimeLibs;
        text = ''
          export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          if [ -d /run/opengl-driver/share/vulkan/icd.d ]; then
            export VK_ICD_FILENAMES="$(ls /run/opengl-driver/share/vulkan/icd.d/*.json | tr '\n' ':')"
            export VK_ICD_FILENAMES="''${VK_ICD_FILENAMES%:}"
          fi
          exec "$PWD/nix/play.sh" "$@"
        '';
      };

      formatter.${system} = pkgs.nixpkgs-fmt;
    };
}
