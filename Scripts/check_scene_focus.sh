#!/usr/bin/env bash
# The focused, offline checks of the scene focus (docs/testing-scene-focus.md):
#   1. the focus, accessibility and demo tests; the matrix writes its pictures to .build/hascs-focus
#   2. the real demo program with traps for the Keychain, global hotkeys and the network
#   3. every expected picture, its size and the manifest
# It shows no window, sends no keys and never touches the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
OUT="$ROOT/.build/hascs-focus"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/hascs-focus.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
fail() { echo "check_scene_focus: $*" >&2; exit 1; }

swift build --build-tests
BIN=$(swift build --show-bin-path)
rm -rf "$OUT"
mkdir -p "$OUT"

# --- 1. The tests. The four parts of the matrix and the other suites run at the same time.
swift test list --skip-build 2>/dev/null > "$WORK/all"
JOBS=(matrix-five-light matrix-five-dark matrix-nine-light matrix-nine-dark focus activation accessibility demo)
select_tests() {
    case "$1" in
        matrix-five-light) grep '\.SceneFocusTests/testMatrixFiveLight$' ;;
        matrix-five-dark) grep '\.SceneFocusTests/testMatrixFiveDark$' ;;
        matrix-nine-light) grep '\.SceneFocusTests/testMatrixNineLight$' ;;
        matrix-nine-dark) grep '\.SceneFocusTests/testMatrixNineDark$' ;;
        focus) grep '\.SceneFocusTests/' | grep -vE '/test(Matrix|Activation|NoOutline)' ;;
        activation) grep -E '\.SceneFocusTests/test(Activation|NoOutline)' ;;
        accessibility) grep '\.SceneAccessibilityTests/' ;;
        demo) grep '\.SceneFocusDemoTests/' ;;
    esac < "$WORK/all"
}
PIDS=()
for job in "${JOBS[@]}"; do
    select_tests "$job" > "$WORK/$job.tests" || fail "no tests found for $job"
    HASCS_FOCUS_DIR="$OUT" xcrun xctest -XCTest "$(paste -sd, "$WORK/$job.tests")" \
        "$BIN/HAScSPackageTests.xctest" > "$WORK/$job.log" 2>&1 &
    PIDS+=($!)
done

# --- 2. The demo. A call to the Keychain or a global hotkey, or a connection, kills the program.
traps() {
    xcrun clang -dynamiclib -o "$WORK/traps.dylib" -x c - -framework Security -framework Carbon <<'C'
#include <Carbon/Carbon.h>
#include <Security/Security.h>
#include <unistd.h>
#define TRAP(name) static OSStatus trap_##name() { write(2, "TRAP " #name "\n", sizeof("TRAP " #name)); _exit(97); }
#define INTERPOSE(name) __attribute__((used, section("__DATA,__interpose"))) static const void *pair_##name[2] = { (void *)trap_##name, (void *)name };
#define BOTH(name) TRAP(name) INTERPOSE(name)
BOTH(SecItemCopyMatching) BOTH(SecItemAdd) BOTH(SecItemUpdate) BOTH(SecItemDelete) BOTH(RegisterEventHotKey)
C
    # Proof that the traps work: a program that does what the demo must not do.
    xcrun clang -o "$WORK/control" -x c - -framework Security -framework Carbon <<'C'
#include <Carbon/Carbon.h>
#include <Security/Security.h>
#include <arpa/inet.h>
#include <string.h>
int main(int argc, char **argv) {
    if (!strcmp(argv[1], "keychain")) { CFTypeRef item; SecItemCopyMatching(CFDictionaryCreate(NULL, NULL, NULL, 0, NULL, NULL), &item); }
    if (!strcmp(argv[1], "hotkey")) RegisterEventHotKey(0, 0, (EventHotKeyID){0, 0}, NULL, 0, NULL);
    if (!strcmp(argv[1], "network")) {
        struct sockaddr_in to = { .sin_len = sizeof to, .sin_family = AF_INET, .sin_port = htons(9), .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
        connect(socket(AF_INET, SOCK_STREAM, 0), (struct sockaddr *)&to, sizeof to);
    }
    return 0;
}
C
    local profile='(version 1)(allow default)(deny (with send-signal SIGKILL) network-outbound (remote ip))(deny (with send-signal SIGKILL) network-bind (local ip))'
    local kind status
    for kind in none keychain hotkey network; do
        status=0
        sandbox-exec -p "$profile" env DYLD_INSERT_LIBRARIES="$WORK/traps.dylib" "$WORK/control" "$kind" || status=$?
        case "$kind:$status" in none:0|keychain:97|hotkey:97|network:137) ;; *) echo "the $kind trap does not work ($status)"; return 1 ;; esac
    done
    # This file would be the first choice of the old credential import.
    printf 'HA_URL=https://trap.invalid\nHA_TOKEN=trap\n' > "$WORK/trap.env"
    status=0
    sandbox-exec -p "$profile" env DYLD_INSERT_LIBRARIES="$WORK/traps.dylib" HASCS_ENV_FILE="$WORK/trap.env" \
        "$BIN/HAScS" --scene-focus-demo --check || status=$?
    [[ "$status" == 0 ]] || { echo "the demo stopped with status $status"; return 1; }
}
traps > "$WORK/traps.log" 2>&1 &
TRAPS=$!

failed=0 total=0
for i in "${!JOBS[@]}"; do
    job=${JOBS[$i]} status=0
    wait "${PIDS[$i]}" || status=$?
    expected=$(grep -c . "$WORK/$job.tests")
    line=$(grep -E '^[[:space:]]*Executed [0-9]+ test' "$WORK/$job.log" | tail -1 || true)
    executed=$(sed -nE 's/^[[:space:]]*Executed ([0-9]+) test.*/\1/p' <<< "$line")
    if [[ "$status" != 0 || "${executed:-0}" != "$expected" || "$line" == *skipped* ]]; then
        grep -E 'error:|Fatal|skipped' "$WORK/$job.log" | head -20 >&2 || tail -20 "$WORK/$job.log" >&2
        echo "FAILED $job: status $status, $expected tests expected, ${executed:-0} run" >&2
        failed=1
    else
        echo "passed $job: $executed"
        total=$((total + executed))
    fi
done
status=0
wait "$TRAPS" || status=$?
cat "$WORK/traps.log"
if [[ "$status" != 0 ]] || ! grep -q '^DEMO_CHECK presets=80 failed=0' "$WORK/traps.log"; then echo 'FAILED demo isolation' >&2; failed=1; fi
[[ "$failed" == 0 ]] || fail 'some checks failed'

# --- 3. The pictures. The list is written here again, so a case that the tests lose is found.
/usr/bin/python3 -I - "$OUT" <<'PY'
import hashlib, json, pathlib, struct, sys
out = pathlib.Path(sys.argv[1])
states = """idle-first idle-ordinary idle-last hover-first hover-ordinary unavailable-first unavailable-ordinary
reorder-first reorder-ordinary reorder-unavailable-first reorder-unavailable-ordinary drop-first drop-ordinary drop-selected
busy-first busy-ordinary success-first success-ordinary error-first error-ordinary""".split()
expected = {f"{c}_{s}_{t}_{v}.png" for c in ("five", "nine") for s in states for t in ("light", "dark") for v in ("color", "gray")}
images, problems = [], []
for part in sorted(out.glob("part-*.json")):
    images += json.loads(part.read_text())
    part.unlink()
listed = {image["file"] for image in images}
problems += [f"not in the manifest: {name}" for name in sorted(expected - listed)]
problems += [f"unexpected: {name}" for name in sorted((listed | {p.name for p in out.glob('*.png')}) - expected)]
for image in images:
    path = out / image["file"]
    data = path.read_bytes() if path.exists() else b""
    if len(data) < 10_000 or data[:8] != b"\x89PNG\r\n\x1a\n":
        problems.append(f"empty or damaged: {path.name}")
        continue
    width, height, _, kind = struct.unpack(">IIBB", data[16:26])
    if (width, height) != (1244, 1010) or (image["width"], image["height"]) != (width, height):
        problems.append(f"{path.name} is {width}x{height}, not 1244x1010")
    if (kind in (0, 4)) != (image["variant"] == "gray"):
        problems.append(f"{path.name}: wrong color type {kind}")
    if hashlib.sha256(data).hexdigest() != image["sha256"]:
        problems.append(f"{path.name} differs from the manifest")
if problems:
    sys.exit("\n".join(problems))
images.sort(key=lambda image: image["file"])
(out / "manifest.json").write_text(json.dumps({"images": images}, indent=1, sort_keys=True) + "\n")
print(f"{len(images)} pictures")
PY
echo "SCENE_FOCUS_CHECKS_PASSED: $total tests, $OUT/manifest.json"
