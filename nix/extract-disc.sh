#!/usr/bin/env bash
# Extract your own Mario Kart Wii disc image into Assets/:
#
#   Assets/main.dol        - translated by the translator
#   Assets/StaticR.rel     - translated by the translator
#   Assets/DATA/           - the disc filesystem the *runtime* streams from
#                            (tracks, textures, audio); pointed at by
#                            [paths] dvd_root. nix/play.sh wires that up.
#
# A full extraction is ~4.6 GB and is required to actually play: the runtime
# reads game data lazily from the disc image, exactly like the console does.
#
# Prefers `nodtool` (what the official installer uses); falls back to
# `dolphin-tool` from nixpkgs (dolphin-emu). Run inside `nix develop`, or with:
#   nix shell nixpkgs#dolphin-emu -c bash nix/extract-disc.sh <disc>
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
workspace=$(cd "$script_dir/.." && pwd)
assets="$workspace/Assets"

die() { echo "extract-disc.sh: error: $*" >&2; exit 1; }

[[ $# -eq 1 ]] || die "usage: nix/extract-disc.sh <disc.iso|disc.wbfs|disc.rvz|disc.gcz|disc.ciso|disc.wia>"
disc=$1
[[ -f "$disc" ]] || die "disc image not found: $disc"
disc=$(cd "$(dirname "$disc")" && pwd)/$(basename "$disc")
mkdir -p "$assets"

have_dol=0; have_rel=0; have_data=0
[[ -f "$assets/main.dol" ]] && have_dol=1
[[ -f "$assets/StaticR.rel" ]] && have_rel=1
[[ -d "$assets/DATA/files" && -d "$assets/DATA/sys" ]] && have_data=1
if (( have_dol && have_rel && have_data )); then
    echo "Assets/main.dol, Assets/StaticR.rel and Assets/DATA already exist; nothing to do."
    echo "(delete them to re-extract from a different disc)"
    exit 0
fi

staging=$(mktemp -d "$assets/.extract-XXXXXX")
trap 'rm -rf "$staging"' EXIT

if command -v nodtool >/dev/null 2>&1; then
    echo "Extracting with nodtool ..."
    "$(command -v nodtool)" extract --allow-dolphin-fst --output "$staging/DATA" "$disc" >/dev/null
elif command -v dolphin-tool >/dev/null 2>&1; then
    echo "Extracting with dolphin-tool ..."
    # dolphin-tool creates its own DATA/ directory inside the output path.
    dolphin-tool extract -i "$disc" -o "$staging" >/dev/null
else
    die "neither nodtool nor dolphin-tool found on PATH. Inside the dev shell run: nix shell nixpkgs#dolphin-emu -c bash $0 $disc"
fi

# Both tools nest the partition contents differently; locate the real files
# instead of assuming one layout.
dol=$(find "$staging" -type f -name main.dol -print -quit)
rel=$(find "$staging" -type f -name StaticR.rel -print -quit)
data=$(find "$staging" -type d -name files -path '*/DATA/*' -print -quit)
[[ -n "$dol" ]] || die "disc has no main.dol - not a Wii disc image?"
[[ -n "$rel" ]] || die "disc has no StaticR.rel - is this Mario Kart Wii?"
[[ -n "$data" ]] || die "disc has no DATA/files tree - is this a Wii disc image?"
data=$(dirname "$data")

if (( have_data )); then
    echo "Reusing the existing Assets/DATA tree."
else
    # Stage the two files first: moving the DATA tree would invalidate their paths.
    cp "$dol" "$staging/staged-main.dol"
    cp "$rel" "$staging/staged-StaticR.rel"
    dol="$staging/staged-main.dol"
    rel="$staging/staged-StaticR.rel"
    echo "Installing the disc filesystem into Assets/DATA ..."
    rm -rf "$assets/DATA"
    mv "$data" "$assets/DATA"
fi

install -m 644 "$dol" "$assets/main.dol"
install -m 644 "$rel" "$assets/StaticR.rel"

echo
echo "Extracted:"
sha256sum "$assets/main.dol" "$assets/StaticR.rel"
echo
# local-build.sh pins clean-input digests in projects/*/recomp.yml and rejects anything else.
dol_sha=$(sha256sum "$assets/main.dol" | cut -d' ' -f1)
if grep -rqs "$dol_sha" "$workspace/projects"; then
    echo "This DOL matches a pinned release manifest under projects/ - good to build."
else
    echo "warning: this DOL hash is not pinned by any projects/*/recomp.yml." >&2
    echo "         Only clean PAL (RMCP01), NTSC-U (RMCE01) and NTSC-J (RMCJ01) discs work;" >&2
    echo "         local-build.sh will refuse to translate an unrecognised one." >&2
fi
echo
echo "dvd_root for Config.toml: $assets/DATA   (nix/play.sh sets this automatically)"
