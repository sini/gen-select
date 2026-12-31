# gen-select takes ONE library dependency: gen-algebra, for the identity-regime discipline
# `selectorEq` reads. Nothing else — no nixpkgs.lib, which was always unused.
#
# ★ THE ZERO-DEPENDENCY CLAIM IS RETIRED KNOWINGLY, not eroded. It held while conservative
# equality was `a.name == b.name` and the vendored copy really was the "one trivial line"
# the old note priced. It stopped holding when the relation became a dispatch over a tagged
# sum with a mint comparison on one arm: a ~40-line discipline in four libraries is four
# readers of one sum that can drift apart, and gen-algebra is the one that AUTHORS the tag.
# gen-algebra declares no inputs of its own, so a consumer of gen-select gains a leaf and
# no closure — which is what makes the edge cheap enough to be worth the consolidation.
#
# Takes its dependency as a named argument: `import ./lib { algebra = <gen-algebra.lib>; }`.
{ algebra }:
let
  # ONE reader of gen-schema's provenance mark, shared by the two kind-admission sites this library
  # has. It is not published: the seam's test is this library's own business, and a second copy in
  # the adapter is how two readers of one tagged sum stop agreeing.
  isSchemaKind = import ./kind-mark.nix { inherit (algebra) hasMark; };
  stampOk = import ./kind-stamp.nix;

  # A KIND KEY: what a kind selector carries and what an adapter projects as `__identity.kind`. The
  # minted identity is the key (owner-ruled 2026-09-25); `name` is display and
  # errors only; `sealed` is the kind's sealed subjects, read so that two kinds minting one mark and
  # differing only at a sealed component are REFUSED by name rather than collapsed (ADR-0034). All
  # three are shared references into the kind value, so the digest is paid once per KIND: nothing
  # here mints, and nothing forces the mark before a comparison demands it.
  kindKey = k: {
    identity = algebra.markOf k;
    name = k.kind;
    sealed =
      k.__sealed
        or (throw "gen-select: the kind value '${k.kind}' carries a mark but no sealed subjects (`__sealed`), so it cannot be compared as gen-schema's own `kindEq` compares it. Take the kind from a gen-schema that stamps both.");
  };

  # A SELECTOR's kind key: `kindKey`, whose `identity` refuses a kind value that is not the value its
  # schema built (`./kind-stamp.nix`), as gen-schema's `kindEq` refuses it. In `identity` because
  # every comparison reads it first, so the refusal holds at equal and unequal marks alike; read once
  # per selector, never per node. A kind value carrying no stamp is refused too, as gen-schema's own
  # `kindEq` refuses it: nothing ties its mark to the value.
  selectorKindKey = k: {
    identity =
      if !(k ? __kindSelf) then
        throw "gen-select: the kind value '${k.kind}' carries a mark but no completion stamp (`__kindSelf`), so nothing ties the mark to this value, as gen-schema's own `kindEq` refuses it. Take the kind from a gen-schema that stamps it."
      else if !(stampOk k) then
        throw "gen-select: the kind value '${k.kind}' is not the value its schema built: a `//` over a kind value keeps its mark while changing what the mark stands for, and gen-schema's own `kindEq` refuses it. Pass the kind value the schema published."
      else
        algebra.markOf k;
    name = k.kind;
    sealed =
      k.__sealed
        or (throw "gen-select: the kind value '${k.kind}' carries a mark but no sealed subjects (`__sealed`), so it cannot be compared as gen-schema's own `kindEq` compares it. Take the kind from a gen-schema that stamps both.");
  };

  # A NODE's kind key: `kindKey` with the kind value itself as `value`, which the stamp is read on and
  # off which `sel.subkind` reads the kind's transitive ancestors, gen-schema's `__kindAncestors`
  # (mark -> ancestor kind value). Node side only: a selector's payload stays `kindKey`'s three
  # fields. A kind value from a gen-schema that publishes no map is one `sel.subkind` refuses by name.
  #
  # Destructured rather than `kindKey k // { … }`: the adapters call this once per NODE, and a formal
  # binds the kind's attribute itself where a selection allocates a thunk for it, so `name`,
  # `sealed` and `value` cost nothing. Every caller has passed `isSchemaKind`, so `kind` and the mark
  # are present; the default is thunked only when its attribute is absent, so the `__sealed` refusal
  # stays lazy. The mark is read through gen-algebra's `markOf` off the whole value, never
  # `__mint.minted` raw.
  projectedKindKey =
    k@{
      kind,
      __sealed ? throw "gen-select: the kind value '${kind}' carries a mark but no sealed subjects (`__sealed`), so it cannot be compared as gen-schema's own `kindEq` compares it. Take the kind from a gen-schema that stamps both.",
      ...
    }:
    {
      identity = algebra.markOf k;
      name = kind;
      sealed = __sealed;
      # The kind value itself, a shared binding: what the stamp is read on (`nodeStamped`).
      value = k;
    };

  # THE STAMP ON THE NODE SIDE: a node's projected kind key whose kind value is not the value its
  # schema built is refused by name, by the same decision a selector's kind takes
  # (`./kind-stamp.nix`). Read only where the node's mark, or an ancestor's, has already met the
  # selector's, so a node of another kind has its kind value unread. A key with no `value` is a hand
  # projection, taken on the caller's word as its mark is.
  nodeStamped =
    site: k:
    stamped k
    || throw "${site}: the node's kind value '${k.name}' is not the value its schema built: a `//` over a kind value keeps its mark while changing what the mark stands for, and gen-schema's own `kindEq` refuses it. Project the kind value the schema published.";

  # THE ONE KIND RELATION: gen-schema's `kindEq` subject handed to the same helper `kindEq` calls, so
  # `selectorEq` decides what the producer's own door decides — true, false, or a refusal by name at
  # a sealed collision. Where `a` is a node's key, its stamp is read at equal marks, so a node whose
  # own kind value is a `//` copy is refused as `kindEq` refuses it. A selector's key carries no
  # `value`: its stamp was read at the constructor (`selectorKindKey`).
  #
  # Distinct marks decide `false` before either subject is built. That is the helper's own first
  # arm, taken early because the matcher runs this once per NODE: measured on the hub bench's
  # `kindMatch` at n=1600, building both subjects for every node cost 10,406 thunks more than
  # deciding the non-matching half here. Equal marks always reach the helper, so the true/refused
  # decision has one author.
  # The stamp and the sealed comparison asked together: `served` answers `true` where `kindEq` would,
  # and anything else (false, or a throw) takes `kindEq`'s own path, which says why. `honest` is the
  # stamp where `==` answers, which allocates nothing; `stamped` falls back to `stampOk` where it
  # throws.
  honest = v@{ __kindSelf, ... }: builtins.isFunction __kindSelf && __kindSelf null == v;
  served =
    {
      sealed,
      value ? null,
      ...
    }:
    other:
    builtins.isAttrs sealed
    && sealed == other.sealed
    && !(sealed ? __departed)
    && (value == null || value ? __kindSelf && honest value);
  stamped =
    {
      value ? null,
      ...
    }:
    value == null || value ? __kindSelf && ((builtins.tryEval (honest value)).value || stampOk value);
  kindEq =
    site: a: b:
    if a.identity != b.identity then
      false
    else if (builtins.tryEval (served a b)).value then
      true
    else
      assert nodeStamped site a;
      algebra.sealedCollisionEq site
        {
          inherit (a) name sealed;
          mark = a.identity;
        }
        {
          inherit (b) name sealed;
          mark = b.identity;
        };

  # THE ONE ENTITY RELATION. An entity key is `{ id_hash; kind = kindKey; }`.
  # Distinct stamps decide `false` without reading either kind. Equal stamps: gen-schema mints
  # `id_hash` over the kind's MARK (U2), so equal stamps carry equal marks, and a mark is minted over
  # the kind's component tags, which put the sealed marker at every sealed path. So equal stamps have
  # the same SEALED KEY SET, and the entity's identity is total exactly when that set is empty. When
  # it is not, the decision is `kindEq`'s: true, or a refusal by name at a sealed collision. Different
  # marks at an equal stamp is not a collision; it is a kind that is not its entry's kind (or a
  # gen-schema whose stamp omits the mark), refused by name.
  entityEq =
    site: a: b:
    if a.id_hash != b.id_hash then
      false
    else if a.kind.identity != b.kind.identity then
      throw "${site}: two entries share the id_hash '${a.id_hash}' but carry kinds with different marks ('${a.kind.name}', '${b.kind.name}'); gen-schema mints an entry's id_hash over its kind's mark, so one of these kinds is not its entry's kind. Pass each entry's own kind value."
    else
      kindEq site a.kind b.kind;

  # A SELECTOR's kind key, or a refusal by name. The `entity` and `coord` arms
  # read the selector's `kind` at an equal stamp, where a hand-built record that omits it, or carries
  # a kind NAME or a record short of `{ identity; name; sealed; }`, would otherwise abort uncatchably
  # on the attribute access (`attribute 'kind' missing`, `expected a set but found a string`) instead
  # of refusing (ADR-0025 item 1). One predicate, the one the `sel.kind` arm of ./match.nix writes
  # inline for the node side; it is read only at an equal stamp, so it costs O(matches).
  selectorKind =
    site: ctor: s:
    let
      k = s.kind or null;
    in
    if builtins.isAttrs k && k ? identity && k ? name && k ? sealed then
      k
    else
      throw "${site}: a `${s.__sel}` selector record carries ${
        if k == null then
          "no `kind`"
        else if builtins.isString k then
          "the kind name \"${k}\" as its `kind`"
        else
          "a `kind` that is not a kind key ({ identity; name; sealed; }); got ${builtins.typeOf k}"
      } (a hand-built record?). Build it with ${ctor}.";

  constructors = import ./constructors.nix {
    inherit
      isSchemaKind
      selectorKindKey
      kindEq
      entityEq
      selectorKind
      algebra
      ;
  };
  match = import ./match.nix {
    inherit
      kindKey
      kindEq
      entityEq
      selectorKind
      nodeStamped
      stamped
      served
      ;
  };
  # Siblings also depend on the child domain when implemented by a same-parent scan.
  protectDerived =
    inverse: names:
    if !builtins.isList names || names == [ ] then
      names
    else
      let
        parent = builtins.elem "parent" names;
        children = builtins.elem "children" names;
        extra =
          if parent then
            (
              if inverse then
                [
                  "ancestors"
                  "children"
                  "siblings"
                ]
              else
                [
                  "ancestors"
                  "siblings"
                ]
            )
          else if children then
            [ "siblings" ]
          else
            [ ];
      in
      if extra == [ ] then names else names ++ builtins.filter (n: !(builtins.elem n names)) extra;
  scopeAdapter = import ./adapters/scope.nix {
    protect = protectDerived false;
    inherit isSchemaKind projectedKindKey;
  };
  graphAdapter = import ./adapters/graph.nix { inherit (match) matches; };
  registryAdapter = import ./adapters/registry.nix {
    protect = protectDerived true;
    inherit isSchemaKind projectedKindKey;
  };
  programAdapter = import ./adapters/program.nix { };
  productAdapter = import ./adapters/product.nix {
    protect = protectDerived true;
    inherit (constructors) and;
    inherit isSchemaKind selectorKindKey projectedKindKey;
  };
in
constructors
// {
  inherit (match) matches declaredOnly matching;
  adapters = {
    scope = scopeAdapter;
    graph = graphAdapter;
    registry = registryAdapter;
    product = productAdapter;
    program = programAdapter;
  };
}
