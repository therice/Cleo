#!/usr/bin/env bash
set -euo pipefail

repo=$(git rev-parse --show-toplevel)
cd "$repo"
baseline=${1:-2027.0.5}
legacy_commit=$(git rev-parse --verify --end-of-options "$baseline^{commit}")
busted=${BUSTED:-busted}
scratch=$(mktemp -d "${TMPDIR:-/tmp}/cleo-compatibility.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT

legacy="$scratch/legacy"
mkdir -p "$legacy/Test/Compatibility"
git archive "$legacy_commit" | tar -xf - -C "$legacy"
cp Test/Compatibility/RaidProtocol.lua "$legacy/Test/Compatibility/RaidProtocol.lua"

run_phase() (
    cd "$1"
    CLEO_COMPAT_PHASE=$2 CLEO_COMPAT_TRANSCRIPT=$3 \
        "$busted" -o gtest --pattern=RaidProtocol.lua Test/Compatibility/RaidProtocol.lua
)

run_raid() {
    local master=$1 raider=$2 transcript="$scratch/$3.wire"
    printf '\n%s\n' "$3"
    run_phase "$master" announce "$transcript"
    run_phase "$raider" respond "$transcript"
    run_phase "$master" award "$transcript"
    run_phase "$raider" close "$transcript"
}

run_raid "$legacy" "$repo" "Cleo $baseline master looter with current raider"
run_raid "$repo" "$legacy" "Current master looter with Cleo $baseline raider"
