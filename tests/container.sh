#!/usr/bin/env bash
# Runs the test suite locally in throwaway containers, using Apple's
# `container` CLI if present, else docker.
#   tests/container.sh [IMAGE...]   (default: debian, fedora, arch)
set -u
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

images=("$@")
[ ${#images[@]} -gt 0 ] || images=(debian:stable-slim fedora:latest archlinux:latest)

if command -v container > /dev/null 2>&1; then
	run=(container run --rm)
else
	run=(docker run --rm)
fi

status=0
for image in "${images[@]}"; do
	extra=()
	# The official Arch image is x86_64-only
	[[ $image == archlinux* ]] && extra=(--arch amd64)
	[[ $image == archlinux* && ${run[0]} == docker ]] && extra=(--platform linux/amd64)
	log=$(mktemp)
	echo "== $image (log: $log)"
	"${run[@]}" ${extra[@]+"${extra[@]}"} -v "$PWD:/src:ro" "$image" sh /src/tests/ci.sh > "$log" 2>&1 || status=1
	grep -E '^(FAIL|RESULT)' "$log" || tail -5 "$log"
done
exit $status
