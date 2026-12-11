{ isSchemaKind, projectedKindKey }:
{
  mkContext =
    {
      node,
      # id -> [id]: the scope's ordered child relation. Pass gen-scope's query surface,
      # `childrenIds = genScope.childrenIds <evaluation>;`, which composes the selected,
      # spawned and `nta` halves in production order. No default: the `children` attribute
      # alone is the selected half, a different node set than the evaluator materializes.
      childrenIds,
      # Projection from a scope node to the attrset that `attrs` selectors
      # match against. The default surfaces the node's `kind` alongside its
      # decls so positional-kind `attrs` matching works out of the box; the node's
      # kind wins over a same-named decl key because positional kind is
      # authoritative.
      project ? (n: (n.decls or { }) // { inherit (n) kind; }),
      # id -> entry | null. Default suits the common case where the node ITSELF is
      # identity-bearing (carries id_hash at its own top level) — no framework
      # convention assumed, mirroring the registry adapter's entryFor default
      # (registry.nix, `if d ? id_hash then d else null`). A node whose identity
      # lives elsewhere (e.g. under a framework's own decls key) supplies an
      # explicit entryFor; the substrate never reads a framework's private
      # convention by default (ADR-0035).
      entryFor ? (
        id:
        let
          n = node id;
        in
        if n ? id_hash then n else null
      ),
      # Accessor names (drawn from data/parent/children/ancestors/siblings/containedAs) that
      # read a graph still under construction. Passed straight through to the
      # returned context for gen-select's discrete/monotone separation
      # (match.nix's discreteCtx) to clear at a non-monotone read. Conservative
      # default: a context that declares nothing in flight is unchanged.
      inFlight ? [ ],
      # id -> label | null: the label of each node's incoming containment edge. Pass gen-scope's
      # query, `containedAs = genScope.containedAs <evaluation>;`, as `childrenIds` is passed: it
      # answers every channel (a root's label, a spawned child's entry key, an `nta` child's NTA
      # name). No record field is read. Absent, the context carries no label accessor and
      # `sel.containedAs` refuses it as label-blind; every other selector is untouched.
      containedAs ? null,
    }:
    let
      # The totality doors on the required `childrenIds` (product.nix's `coordsFor` shape):
      # a non-function, a wrong-shaped result or an under-applied query would otherwise
      # surface from `children` as a plausible non-list, and from `siblings`/`has` as an
      # uncatchable type error (ADR-0025 item 1).
      childrenOf =
        id:
        if !(builtins.isFunction childrenIds) then
          throw "gen-select: adapters.scope.mkContext's `childrenIds` must be a function (id -> [id]); got ${builtins.typeOf childrenIds}."
        else
          let
            c = childrenIds id;
          in
          if !(builtins.isList c) then
            throw "gen-select: adapters.scope.mkContext's `childrenIds` must return a list of child ids for node ${id}; got ${builtins.typeOf c} (an under-applied `genScope.childrenIds` returns a function here)."
          else
            c;
    in
    (
      if containedAs == null then
        { }
      else if builtins.isFunction containedAs then
        { inherit containedAs; }
      else
        throw "gen-select: adapters.scope.mkContext's `containedAs` must be a function (id -> label | null); got ${builtins.typeOf containedAs}."
    )
    // {
      inherit inFlight;
      # __identity is composed OUTSIDE the projection and merged last, so it is
      # always present (record or null) and a user decl named __identity can never
      # shadow it (reserved-namespace discipline). `kind` is the node's carried kind
      # value's key, or a named refusal (see below): a positional node kind is a
      # name, not a kind declaration, and is never projected as one. A malformed
      # `entryFor` result surfaces at the first `id_hash` access (missing attribute),
      # never a silent null.
      data =
        id:
        let
          n = node id;
        in
        (project n)
        // {
          __identity =
            if !(builtins.isFunction entryFor) then
              throw "gen-select: adapters.scope.mkContext's `entryFor` must be a function (id -> entry | null); got ${builtins.typeOf entryFor}."
            else
              let
                e = entryFor id;
              in
              if e == null then
                null
              else
                {
                  # Surfaces at the first id_hash access (never a silent null). Raised as an explicit
                  # named throw rather than a bare missing-attribute so the loud-failure
                  # law stays observable under builtins.tryEval (Nix does not catch native
                  # missing-attribute errors).
                  id_hash =
                    if e ? id_hash then
                      e.id_hash
                    else
                      throw "gen-select: entryFor returned a value without id_hash for node ${id}; a registry entry must carry id_hash.";
                  # The node's KIND VALUE: gen-scope stamps the value
                  # its kind declares (`mkKind { kindValue = schema.<kind>; }`) on every node of
                  # that kind as the record field `kindValue`, and this projects its key exactly
                  # as the registry adapter does (`normalizeKind`/`projectedKindKey`), so `sel.kind` compares
                  # minted identities. A node carrying none is REFUSED by name, lazily: its `kind`
                  # is a positional NAME and is never compared as a kind. Lazy, so `attrs` matching
                  # on the projected `kind` is unaffected, and so is `sel.node` for a kind with
                  # no sealed components (the stamp decides alone); at an equal stamp whose kind
                  # HAS sealed components, `sel.node` demands the node's kind and reaches it.
                  kind =
                    let
                      v = n.kindValue or null;
                    in
                    if isSchemaKind v then
                      projectedKindKey v
                    else if v == null then
                      throw "gen-select: adapters.scope.mkContext: node ${id} (kind ${
                        builtins.toJSON (n.kind or null)
                      }) carries no kind value; sel.kind, and sel.node at a stamp whose kind has sealed components, compare minted kind identities. Declare the kind's value on its gen-scope kind (`mkKind { kindValue = schema.<kind>; }`)."
                    else
                      throw "gen-select: adapters.scope.mkContext: node ${id} carries a `kindValue` with no mint-backed mark (`__mint.minted`; a kind's identity comes only from the one mint); a hand-written `{ kind = ...; ... }` is not a kind value.";
                  entry = e;
                };
        };
      parent = id: (node id).parent;
      children = childrenOf;
      ancestors =
        id:
        let
          go =
            visited: nid:
            let
              p = (node nid).parent;
            in
            if p == null then
              [ ]
            else if visited ? ${p} then
              [ ]
            else
              [ p ] ++ go (visited // { ${p} = true; }) p;
        in
        go { ${id} = true; } id;
      siblings =
        id:
        let
          p = (node id).parent;
        in
        if p == null then [ ] else builtins.filter (cid: cid != id) (childrenOf p);
    };
}
