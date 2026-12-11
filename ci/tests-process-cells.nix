# THE PER-PROCESS CELLS — one evaluation per process, so the evaluator's own counters
# (`NIX_SHOW_STATS`) describe exactly one fixture. Read by `tests-process.nix`.
#
# The libraries are wired through their standalone entries with every dependency passed as a
# formal, so no entry fetches: the sources arrive as arguments (store paths in the runner's
# closure), never through `fetchTree`. `libSrc` is the runner's seam: a control arm evaluates the
# SAME fixture against a patched copy of `lib/`.
{
  arm,
  libSrc,
  algebraSrc,
  preludeSrc,
  graphSrc,
  identitySrc,
  memoSrc,
  typesSrc,
  scopeSrc,
  mergeSrc,
  schemaSrc,
}:
let
  algebra = import algebraSrc { };
  prelude = import preludeSrc { };
  identity = import identitySrc { };
  graph = import graphSrc { inherit prelude; };
  memo = import memoSrc { inherit prelude graph; };
  types = import typesSrc { inherit prelude identity algebra; };
  S = import scopeSrc {
    inherit
      prelude
      graph
      identity
      algebra
      ;
  };
  merge = import mergeSrc {
    inherit prelude types memo;
    scope = S;
  };
  genSchema = import schemaSrc {
    inherit
      prelude
      merge
      algebra
      identity
      graph
      ;
  };
  sel = import libSrc { inherit algebra; };

  opt = merge.mkOption {
    type = merge.types.str;
    default = "1";
  };
  schema = genSchema.evalSchema { } [
    {
      config.schema.thimble.options.c = opt;
      config.schema.needle.options.c = opt;
    }
  ];

  # N roots `h<i>` (kind thimble, root label `hosts`), each spawning `kids` needles: the first half
  # under the entry `needles`, the rest under `pins`. A real gen-scope evaluation over U1a's query.
  fixture =
    n: kids:
    let
      hs = builtins.genList (i: "h${toString i}") n;
      half = kids - kids / 2;
      under =
        label: keys: _self: id:
        builtins.listToAttrs (
          map (k: {
            name = "${id}/${label}/${k}";
            value.decls = { };
          }) keys
        );
      keysOf = from: count: builtins.genList (i: "k${toString (from + i)}") count;
      ev =
        S.eval
          {
            parseParent =
              id:
              let
                p = builtins.filter builtins.isString (builtins.split "/" id);
              in
              if builtins.length p == 1 then null else builtins.head p;
          }
          { children = _: _: { }; }
          (
            S.mkRoots {
              kinds = S.mkKinds [
                (S.mkKind { kindValue = schema.needle; } "needle")
                (S.mkKind {
                  kindValue = schema.thimble;
                  below = [ "needle" ];
                  spawns.needles = {
                    produced = "needle";
                    builder = under "needles" (keysOf 0 half);
                  };
                  spawns.pins = {
                    produced = "needle";
                    builder = under "pins" (keysOf half (kids - half));
                  };
                } "thimble")
              ];
              parentGraph = S.graph.overlays (map S.graph.node hs);
              kindById = builtins.listToAttrs (
                map (h: {
                  name = h;
                  value = "thimble";
                }) hs
              );
              containedAs = builtins.listToAttrs (
                map (h: {
                  name = h;
                  value = "hosts";
                }) hs
              );
            }
          );
      ctx = sel.adapters.scope.mkContext {
        inherit (ev) node;
        childrenIds = S.childrenIds ev;
        entryFor = id: ev.node id;
        containedAs = S.containedAs ev;
      };
    in
    {
      inherit ctx;
      ids = ev.allNodeIds;
    };

  selectors = {
    # B5 (a): an ancestor-reading selector
    parent = sel.child {
      parent = sel.kind schema.thimble;
      child = sel.kind schema.needle;
    };
    # B5 (b): the corpus's node-local target shape
    local = sel.anyOf [
      (sel.kind schema.thimble)
      (sel.kind schema.needle)
      (sel.subkind schema.thimble)
    ];
    # B7.5
    attrs = sel.attrs { kind = "needle"; };
    label = sel.containedAs "needles";
    child = sel.child {
      parent = sel.containedAs "hosts";
      child = sel.containedAs "needles";
    };
  };
  # The per-node filter, written as `matching` would write it: the context bound once, so the two
  # arms differ only in the lever (a per-call `f.ctx` would cost one thunk per node of its own).
  perNode =
    f: s:
    let
      c = f.ctx;
    in
    builtins.filter (id: sel.matches s id c) f.ids;

  # A selector-tree chain of allow-listed tags, `depth` deep: `not` and `within` alternating.
  chain =
    depth:
    builtins.foldl' (s: i: if builtins.bitAnd i 1 == 0 then sel.not s else sel.within s) sel.star (
      builtins.genList (i: i) depth
    );

  # <family>-<n>: family = what, n = size.
  parsed = builtins.match "(.*)-([0-9]+)" arm;
  what =
    if parsed == null then
      throw "tests-process-cells: arm ${arm} is not <what>-<n>"
    else
      builtins.elemAt parsed 0;
  n = builtins.fromJSON (builtins.elemAt parsed 1);
  f1 = fixture n 1;
  f4 = fixture n 4;
  arms = {
    # B4: the door over a chain of `n` selector nodes; the value is the chain returned unchanged.
    door = if sel.declaredOnly (chain n) == chain n then n else throw "door changed the selector";
    door-ctl = if chain n == chain n then n else throw "unreachable";
    # B5: N hosts, one child each.
    lever-parent = builtins.length (sel.matching selectors.parent f1.ctx f1.ids);
    per-parent = builtins.length (perNode f1 selectors.parent);
    lever-local = builtins.length (sel.matching selectors.local f1.ctx f1.ids);
    per-local = builtins.length (perNode f1 selectors.local);
    # B5's razor at size n: the lever answers the per-node set, element for element.
    razor =
      if
        sel.matching selectors.parent f1.ctx f1.ids == perNode f1 selectors.parent
        && sel.matching selectors.local f1.ctx f1.ids == perNode f1 selectors.local
      then
        n
      else
        0;
    # B7.5: N hosts, four children each (two `needles`, two `pins`).
    floor = builtins.length f4.ids;
    attrs = builtins.length (perNode f4 selectors.attrs);
    label = builtins.length (perNode f4 selectors.label);
    child = builtins.length (perNode f4 selectors.child);
  };
in
arms.${what} or (throw "tests-process-cells: unknown arm ${arm}")
