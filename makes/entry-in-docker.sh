#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

img=$1

if ! docker image inspect "${img}" >/dev/null; then
    "${2:-make}" -W Dockerfile target/docker-image.txt
    img=$(cat target/docker-image.txt)
fi

test -e target/fb/simple.fb
# Only this Docker run may supply the simple fixture outputs checked by make verify.
rm -f -- target/fb/pages/simple{-vitals.html,-vitals.json,-badge.svg,.html,.xml,.json,.yaml}

docker run --rm \
    "--user=$(id -u):$(id -g)" \
    -v "$(cd "$(pwd)" && pwd)/target/fb/:/work" \
    -e GITHUB_WORKSPACE=/work \
    -e INPUT_FACTBASE=simple.fb \
    -e INPUT_VERBOSE=true \
    -e INPUT_OUTPUT=pages \
    -e INPUT_COLUMNS=what,when,who \
    -e INPUT_HIDDEN=_id \
    -e INPUT_HIGHLIGHTED=stale,tombstone \
    "${img}"
