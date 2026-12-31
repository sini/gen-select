# THE PROCESS PLANE: counted cells, each evaluated in its OWN evaluator process so that the
# evaluator's counters (`NIX_SHOW_STATS`) describe one fixture (`tests-process-cells.nix`). A thunk
# count is a verdict only for the evaluator that computed it, so this is a program under the
# column's `nix-instantiate`, never a sandboxed check. Locally:
#   nix develop ./ci --command ci --tests-process
#
# What it pins (den-hoag-f77c8 U1b):
# - B4, the door's cost: one walk per selector node. Over a chain of depth d (d + 1 selector nodes)
#   the door's function calls over the chain's own construction are exactly d + 3, at d = 500,
#   1000 and 2000. The door takes no context, so it reads no node.
# - B5, the lever's cost on the changed path: the per-host thunk increment of `matching` against
#   the per-node filter at N = 1, 4, 16, 64 hosts (one child each), flat at every step; strictly
#   below for an ancestor-reading selector, at most for the node-local one. Each bound runs beside
#   its live control, a patched copy of lib/ (patch asserted to land once): the lever switched off
#   must read the per-node increment, so the strict bound cannot hold for it; a lever that computes
#   the class key and still matches every node must read above.
# - B7.5: existing selectors unchanged by the label accessor. The `attrs` and floor increments are
#   pinned at their readings at gen-scope 16845e4f; the label rows are printed, not bounded.
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      apps.tests-process.meta.description = "the door's and the label-path lever's counted cells, one evaluator process each";
      apps.tests-process.program = pkgs.writeShellScriptBin "tests-process" ''
        set -e
        export PATH=${
          pkgs.lib.makeBinPath [
            pkgs.coreutils
            pkgs.gnugrep
            pkgs.gnused
            pkgs.jq
          ]
        }:$PATH
        cells=${./tests-process-cells.nix} libSrc=${../lib}
        srcs=(
          --argstr algebraSrc ${inputs.gen-algebra}
          --argstr preludeSrc ${inputs.gen-scope.inputs.gen-prelude}
          --argstr graphSrc ${inputs.gen-scope.inputs.gen-graph}
          --argstr identitySrc ${inputs.gen-scope.inputs.gen-identity}
          --argstr memoSrc ${inputs.gen-merge.inputs.gen-memo}
          --argstr typesSrc ${inputs.gen-merge.inputs.gen-types}
          --argstr scopeSrc ${inputs.gen-scope}
          --argstr mergeSrc ${inputs.gen-merge}
          --argstr schemaSrc ${inputs.gen-schema}
        )
        TMPDIR=$(mktemp -d)
        export TMPDIR
        trap 'rm -rf "$TMPDIR"' EXIT
        cd "$TMPDIR"
        echo "evaluator: $(nix-instantiate --version | sed -n 1p)"
        # shellcheck disable=SC1091
        source ${inputs.gen-harness.lib.serialEval { inherit pkgs; }}
        serialEvalOptions "$(command -v nix-instantiate)" || {
          echo "tests-process: CONTROL FAILED: the serial options of $(command -v nix-instantiate) could not be resolved" >&2
          exit 2
        }
        echo "tests-process: serial options: ''${SERIAL_EVAL[*]:-(none)}"
        export NIX_STATE_DIR=$TMPDIR/nix-state NIX_LOG_DIR=$TMPDIR/nix-log
        ran=0
        die() {
          echo "tests-process: FAILED at cell $1: $2" >&2
          exit 1
        }
        # <arm> <libdir> <value>: one counted process, exit 0 and the hand-derived value required.
        # Leaves the thunks, calls and attributed bytes (envs list sets values symbols) in t, c, b. A
        # stats file without a counter is a broken instrument and dies as one, never a zero.
        counted() {
          local rc=0
          rm -f "$TMPDIR/stats"
          val=$(NIX_SHOW_STATS=1 NIX_SHOW_STATS_PATH="$TMPDIR/stats" nix-instantiate "''${SERIAL_EVAL[@]}" --eval --strict --readonly-mode \
            --argstr arm "$1" --argstr libSrc "$2" "''${srcs[@]}" "$cells" 2> "$TMPDIR/err") || rc=$?
          ran=$((ran + 1))
          [ "$rc" -eq 0 ] || die "$1" "expected exit 0, got $rc: $(grep -m1 'error:' "$TMPDIR/err" || true)"
          [ "$val" = "$3" ] || die "$1" "expected value $3, got '$val'"
          t=$(jq -e '.nrThunks | numbers' "$TMPDIR/stats") || die "$1" "no nrThunks in the stats: cannot measure"
          c=$(jq -e '.nrFunctionCalls | numbers' "$TMPDIR/stats") || die "$1" "no nrFunctionCalls in the stats: cannot measure"
          b=$(jq -e '[.envs.bytes, .list.bytes, .sets.bytes, .values.bytes, .symbols.bytes] | map(numbers) | if length == 5 then add else error("missing") end' "$TMPDIR/stats") \
            || die "$1" "an attributed-bytes field is absent from the stats: cannot measure"
          echo "$1: thunks $t calls $c bytes $b"
        }
        # <prefix> <libdir> <value-per-host>: the arm at N = 1, 4, 16, 64; leaves the three per-host
        # thunk increments in i1 i2 i3 and the byte increments in j1 j2 j3, and the N = 1 thunks in t1.
        sized() {
          counted "$1-1" "$2" "$3"
          local a=$t ab=$b
          t1=$t
          counted "$1-4" "$2" $((4 * $3))
          local bb=$t bbb=$b
          counted "$1-16" "$2" $((16 * $3))
          local cc=$t cb=$b
          counted "$1-64" "$2" $((64 * $3))
          i1=$(((bb - a) / 3)) i2=$(((cc - bb) / 12)) i3=$(((t - cc) / 48))
          j1=$(((bbb - ab) / 3)) j2=$(((cb - bbb) / 12)) j3=$(((b - cb) / 48))
          [ $((bb - a)) -eq $((3 * i1)) ] && [ $((cc - bb)) -eq $((12 * i2)) ] && [ $((t - cc)) -eq $((48 * i3)) ] \
            || die "$1" "the thunk increments are not whole per host: $a / $bb / $cc / $t"
          echo "$1: per-host thunks $i1 / $i2 / $i3, bytes $j1 / $j2 / $j3, at N = 1: $t1"
        }
        flat() { # <arm>: the three increments are one figure
          [ "$i1" = "$i2" ] && [ "$i2" = "$i3" ] || die "$1" "the per-host increment is not flat: $i1 / $i2 / $i3"
        }

        # B4 — the door visits each selector node once and reads none.
        for d in 500 1000 2000; do
          counted "door-ctl-$d" "$libSrc" "$d"
          base=$c
          counted "door-$d" "$libSrc" "$d"
          [ $((c - base)) -eq $((d + 3)) ] || die "door-$d" "the door made $((c - base)) function calls over a chain of $((d + 1)) selector nodes, not one walk per node plus 2"
        done

        # B5 (a) — an ancestor-reading selector: the lever's increment strictly below the matcher's.
        sized per-parent "$libSrc" 1
        flat per-parent
        per=$i1
        sized lever-parent "$libSrc" 1
        flat lever-parent
        [ "$i1" -lt "$per" ] || die lever-parent "the lever's per-host increment $i1 is not below the per-node filter's $per"
        echo "B5 (a): lever $i1 < per-node $per thunks per host; the lever's constant at N = 1 is $((t1)) thunks"
        # B5 (b) — the node-local target: at most the matcher's.
        sized per-local "$libSrc" 2
        flat per-local
        perl=$i1
        sized lever-local "$libSrc" 2
        flat lever-local
        [ "$i1" -le "$perl" ] || die lever-local "the lever's per-host increment $i1 is above the per-node filter's $perl"
        echo "B5 (b): lever $i1 <= per-node $perl thunks per host"
        # The answers are the per-node filter's, element for element, at every size.
        for n in 1 4 16 64; do counted "razor-$n" "$libSrc" "$n"; done

        # The live controls: patched copies of lib/, each patch asserted to land exactly once.
        cp -r "$libSrc" lib-off
        cp -r "$libSrc" lib-mut
        chmod -R u+w lib-off lib-mut
        # The patch target is the lever's one filter line, asserted present exactly once before the
        # patch and absent after it, so a reformatted or renamed line fails here rather than no-op.
        [ "$(grep -c 'builtins\.filter matches ids' lib-off/match.nix || true)" = 1 ] || die control-off "the lever's filter line is not present exactly once"
        sed -i 's/builtins\.filter matches ids/builtins.filter (id: matchOne selector id ctx) ids/' lib-off/match.nix
        [ "$(grep -c 'builtins\.filter matches ids' lib-off/match.nix || true)" = 0 ] || die control-off "the lever-off patch did not land"
        sed -i 's/builtins\.filter matches ids/builtins.filter (id: builtins.seq keys.''${id}.key (matchOne selector id ctx)) ids/' lib-mut/match.nix
        [ "$(grep -c 'builtins\.seq keys\.''${id}\.key (matchOne selector id ctx)' lib-mut/match.nix || true)" = 1 ] || die control-mut "the match-every-node patch did not land exactly once"
        # The lever switched off reads the per-node increment, so (a)'s strict bound cannot hold for it.
        sized lever-parent "$PWD/lib-off" 1
        [ "$i1" -ge "$per" ] || die control-off "the lever switched off reads $i1, below the per-node $per: the strict bound does not discriminate"
        # A lever computing the class key and still matching every node reads above the matcher.
        sized lever-local "$PWD/lib-mut" 2
        [ "$i1" -gt "$perl" ] || die control-mut "the match-every-node lever reads $i1, not above the per-node $perl: the bound does not discriminate"

        # B7.5 — existing selectors unchanged: the per-host increments at gen-scope 16845e4f.
        sized floor "$libSrc" 5
        flat floor
        [ "$i1" -eq 612 ] || die floor "the enumeration and context cost $i1 thunks per host, not the 612 read at gen-scope 16845e4f"
        sized attrs "$libSrc" 4
        flat attrs
        [ "$i1" -eq 755 ] || die attrs "attrs costs $i1 thunks per host, not the 755 read at gen-scope 16845e4f"
        # The label rows are recorded: no base value exists for a selector the base did not have.
        sized label "$libSrc" 2
        flat label
        sized child "$libSrc" 2
        flat child

        # 0/0 is a false pass: the runner must have executed every cell above.
        [ "$ran" = 50 ] || die runner "expected 50 evaluations, ran $ran"
        echo "tests-process: $ran cells, every exit read, every counter present"
      '';
    };
}
