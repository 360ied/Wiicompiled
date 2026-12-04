#!/usr/bin/env bash
# Make a locally built product self-contained on NixOS.
#
# Two things go wrong with the native build's dynamic dependencies on NixOS:
#
#  1. aurora builds some third-party libraries (zlib-ng) as shared libraries inside the
#     CMake tree, so the linker records native-build/_deps/zlib-build in RUNPATH. That
#     works until the build tree is deleted, moved or --force-clean-build'ed, and NixOS
#     has no /usr/lib/libz.so to fall back to.
#  2. Anything that is only on the build shell's LD_LIBRARY_PATH at link time is not in
#     RUNPATH at all, so the product only runs from inside `nix develop`.
#
# This rewrites the product's RUNPATH to $ORIGIN plus the permanent /nix/store
# directories its libraries actually resolve from, and copies in anything that resolves
# from outside the store. Run it with a zlib on LD_LIBRARY_PATH when the build tree is
# already gone: nix shell nixpkgs#patchelf nixpkgs#zlib -c bash nix/publish-rpath.sh dist
set -euo pipefail

dist=${1:?usage: publish-rpath.sh <dist dir>}

for exe in WiiCompiled RetroRewind; do
    [[ -x "$dist/$exe" ]] || continue

    declare -A keep=()
    while IFS= read -r entry; do
        [[ -n "$entry" && -d "$entry" ]] && keep["$entry"]=1
    done < <(patchelf --print-rpath "$dist/$exe" | tr ':' '\n' | grep '^/nix/store/' || true)

    copied=0
    while read -r name path; do
        [[ -n "${path:-}" ]] || continue
        case "$path" in
            /nix/store/*) keep["${path%/*}"]=1 ;;
            *)
                cp -fL "$path" "$dist/$name"
                copied=$((copied + 1))
                echo "  $exe: bundled $name from ${path%/*}"
                ;;
        esac
    done < <(ldd "$dist/$exe" 2>/dev/null | awk '/=> \// {print $1, $3}')

    missing=$(ldd "$dist/$exe" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ' || true)
    if [[ -n "${missing// /}" ]]; then
        echo "  $exe: warning: unresolved shared libraries: $missing" >&2
        echo "  (run this from a shell that has them on LD_LIBRARY_PATH, e.g. nix develop)" >&2
    fi

    new_rpath='$ORIGIN'
    for entry in "${!keep[@]}"; do
        new_rpath+=":$entry"
    done
    patchelf --set-rpath "$new_rpath" "$dist/$exe"
    echo "  $exe: RUNPATH -> $new_rpath (bundled $copied local librar(y|ies))"
    unset keep
done
