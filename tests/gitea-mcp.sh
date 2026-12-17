#!/bin/sh
set -eu
launcher=${1:-"$(dirname "$0")/../.local/bin/gitea-mcp-launcher"}
[ -x "$launcher" ]
umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/uname" <<'SCRIPT'
#!/bin/sh
echo "$platform"
SCRIPT
cat > "$tmp/security" <<'SCRIPT'
#!/bin/sh
set -eu
touch "$lookup"
[ "$platform:$*" = "Darwin:find-generic-password -s gitea-mcp -a example-user -w" ]
echo test-token
SCRIPT
cat > "$tmp/secret-tool" <<'SCRIPT'
#!/bin/sh
set -eu
touch "$lookup"
[ "$platform:$*" = "Linux:lookup service gitea-mcp account alternate" ]
case "$result" in
	ok) echo test-token ;;
	empty) exit 0 ;;
	error) exit 1 ;;
esac
SCRIPT
cat > "$tmp/gitea-mcp-server" <<'SCRIPT'
#!/bin/sh
set -eu
echo started
[ "$GITEA_ACCESS_TOKEN" = test-token ]
[ -z "${GITEA_ACCESS_TOKEN_FILE+x}" ]
[ "$*" = "-t stdio" ]
SCRIPT
chmod +x "$tmp"/*
export PATH="$tmp:/usr/bin:/bin" GITEA_HOST=https://example.invalid
export GITEA_ACCESS_TOKEN=stale GITEA_ACCESS_TOKEN_FILE=/unused
export platform=Darwin lookup="$tmp/lookup"
unset GITEA_MCP_ACCOUNT
for state in unset empty; do
	if [ "$state" = empty ]; then export GITEA_MCP_ACCOUNT=""; fi
	if "$launcher" > "$tmp/out" 2> "$tmp/err"; then exit 1; fi
	grep -q GITEA_MCP_ACCOUNT "$tmp/err"
	[ ! -e "$lookup" ]
	[ ! -s "$tmp/out" ]
done
export GITEA_MCP_ACCOUNT=example-user
"$launcher" > "$tmp/out"
grep -qx started "$tmp/out"
export platform=Linux GITEA_MCP_ACCOUNT=alternate result=ok
"$launcher" > "$tmp/out"
grep -qx started "$tmp/out"
for result in empty error; do
	if "$launcher" > "$tmp/out" 2> "$tmp/err"; then exit 1; fi
	[ ! -s "$tmp/out" ] && [ -s "$tmp/err" ] || exit 1
done
