#!/usr/bin/env bash
set -euo pipefail

# Run on a native Linux runner for the selected manifest.
cd "$(dirname "$0")/.."
[[ $TAG =~ ^[0-9]+(\.[0-9]+){3}-[a-zA-Z0-9._-]+$ &&
   $DIGEST =~ ^sha256:[0-9a-f]{64}$ &&
   $MODULE_SHA =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid build inputs" >&2; exit 1; }
case "$ARCH/$(uname -m)" in
    amd64/x86_64|arm64/aarch64) ;;
    *) echo "Runner architecture does not match linux/$ARCH" >&2; exit 1 ;;
esac

version=${TAG%%-*}
image="1panel/openresty@$DIGEST"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
pkg="$work/package"
mkdir "$pkg"

# Probe and test exactly the same immutable image, even if the tag moves.
docker pull --platform "linux/$ARCH" "$image"
[[ $(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$image") == "linux/$ARCH" ]]
run_resty=(docker run --rm --network none --platform "linux/$ARCH" --entrypoint /usr/local/openresty/bin/openresty)
"${run_resty[@]}" "$image" -V 2>&1 | tee "$work/openresty.txt"

# Pass only feature switches. Paths, linker flags and third-party module
# directories in nginx -V belong to the image's original build environment.
python3 - "$version" "$work/openresty.txt" > "$work/options" <<'PY'
import re
import shlex
import sys
from pathlib import Path

version, filename = sys.argv[1:]
info = Path(filename).read_text()
if not re.search(r"^nginx version: openresty/" + re.escape(version) + r"(?=\s|$)", info, re.M):
    sys.exit(f"Unexpected image version, expected openresty/{version}")
match = re.search(r"^configure arguments: (.+)$", info, re.M)
if not match:
    sys.exit("No configure arguments found in openresty -V")
args = shlex.split(match[1])
if "--with-stream" not in args or "--without-http" in args:
    sys.exit("The module requires built-in HTTP and stream support")
for arg in dict.fromkeys(args):
    if re.fullmatch(r"--(?:with|without)-[a-z0-9_-]+(?:=dynamic)?", arg):
        print(arg)
PY
mapfile -t options < "$work/options"

fetch=(curl --fail --show-error --silent --location --proto '=https' --retry 4 --connect-timeout 20 --max-time 300)
"${fetch[@]}" "https://openresty.org/download/openresty-$version.tar.gz" -o "$work/resty.tar.gz"
"${fetch[@]}" "https://openresty.org/download/openresty-$version.tar.gz.asc" -o "$work/resty.asc"
gpg --batch --dearmor -o "$work/keyring.gpg" ci/openresty-release.asc
gpgv --keyring "$work/keyring.gpg" --status-fd=1 "$work/resty.asc" "$work/resty.tar.gz" > "$work/verification"
grep -F '[GNUPG:] VALIDSIG 25451EB088460026195BD62CB550E09EA0E98066 ' "$work/verification"
RESTY_SHA256=$(sha256sum "$work/resty.tar.gz" | cut -d' ' -f1)
"${fetch[@]}" "https://codeload.github.com/plusls/brutal-nginx-rs/tar.gz/$MODULE_SHA" -o "$work/module.tar.gz"
tar -xzf "$work/resty.tar.gz" -C "$work"
tar -xzf "$work/module.tar.gz" -C "$work"
resty="$work/openresty-$version"
module="$work/brutal-nginx-rs-$MODULE_SHA"

# ngx-rust reads the configured, patched NGINX headers and objs/Makefile.
# Disable its vendored vanilla NGINX and keep the cdylib module exports.
(cd "$resty" && ./configure -j2 "${options[@]}")
sources=("$resty"/build/nginx-*/)
[[ ${#sources[@]} == 1 && -f "${sources[0]}objs/ngx_auto_config.h" ]]
export NGINX_SOURCE_DIR="${sources[0]%/}"
export NGINX_BUILD_DIR="$NGINX_SOURCE_DIR/objs"
cargo build --manifest-path "$module/Cargo.toml" --locked --release \
    --no-default-features --features export-modules --target-dir "$work/target"
so=ngx_brutal_rs_module.so
install -m 0644 "$work/target/release/lib$so" "$pkg/$so"

# A successful cargo build alone cannot validate NGINX's ABI or the image's libc.
"${run_resty[@]}" \
    --mount "type=bind,src=$pkg,dst=/brutal,readonly" \
    --mount "type=bind,src=$PWD/ci/test.conf,dst=/tmp/brutal.conf,readonly" \
    "$image" -t -c /tmp/brutal.conf

{
    echo "image=1panel/openresty:$TAG"
    echo "platform=linux/$ARCH"
    echo "digest=$DIGEST"
    echo "openresty=$version"
    echo "openresty_sha256=$RESTY_SHA256"
    echo "module=https://github.com/plusls/brutal-nginx-rs/commit/$MODULE_SHA"
    echo "rustc=$(rustc --version)"
    echo "configure=${options[*]}"
    echo "openresty -t (HTTP + stream) passed"
    cat "$work/openresty.txt"
} > "$pkg/BUILDINFO.txt"
(cd "$pkg" && sha256sum "$so" BUILDINFO.txt > SHA256SUMS)
mkdir -p dist
tar -czf "dist/brutal-$TAG-linux-$ARCH.tar.gz" -C "$pkg" "$so" BUILDINFO.txt SHA256SUMS
