{
  door,
  isSchemaKind,
  projectedKindKey,
}:
{
  # A CLOSED DOOR (R5): `prelude.door` refuses a missing required field and an unknown one by name,
  # catchably, before the body binds its formals, and publishes the contract as data. The lambda is
  # the body, unchanged, so every default (including those reading a sibling formal) holds as written.
  mkContext =
    door
      {
        name = "gen-select.adapters.registry.mkContext";
        required = [
          "nodes"
          "data"
          "parent"
        ];
        optional = [
          "kind"
          "entryFor"
          "kindFor"
          "inFlight"
        ];
      }
      (
        {
          nodes,
          data,
          parent,
          # The registry's kind VALUE (e.g. schema.user). Registries are per-kind by
          # construction (mkInstanceRegistry kindValue { … }), so it is always in the
          # caller's hand. Real gen-schema instances carry no type/kind field of their
          # own, so kind projection CANNOT default from the datum — omitting `kind` and
          # `kindFor` projects kind = null and any sel.kind match throws (loud, not the
          # A1 silent-never-match). Validated with the same PROVENANCE guard as sel.kind —
          # the mint-backed mark gen-schema stamps at construction (ADR-0034), not the
          # `? kind && ? options` shape test that admitted any hand-written attrset.
          kind ? null,
          # id -> entry | null. Default suits the common case where `data id` IS the
          # entry (gen-schema instances carry id_hash, so identity is the datum itself).
          entryFor ? (
            id:
            let
              d = data id;
            in
            if d ? id_hash then d else null
          ),
          # id -> kindValue | null. Default = the constant registry kind (every node in a
          # per-kind registry projects that kind); heterogeneous unions pass an explicit per-id
          # accessor. Projected as the kind's KEY (minted identity; ./default.nix `projectedKindKey`). A
          # bare name is REFUSED by name: it is a reference, and resolving it needs the shared
          # resolver.
          kindFor ? (_: kind),
          # Accessor names (drawn from data/parent/children/ancestors/siblings) that
          # read a graph still under construction. Passed straight through to the
          # returned context for gen-select's discrete/monotone separation
          # (match.nix's discreteCtx) to clear at a non-monotone read. Conservative
          # default: a context that declares nothing in flight is unchanged.
          inFlight ? [ ],
        }:
        let
          validatedKind =
            if kind == null then
              null
            else if isSchemaKind kind then
              kind
            else if !(builtins.isAttrs kind) then
              throw "gen-select: adapters.registry.mkContext `kind` expects a gen-schema kind value or null; got ${builtins.typeOf kind}."
            else
              throw "gen-select: adapters.registry.mkContext `kind` expects a gen-schema kind value carrying a mint-backed mark (`__mint.minted`; a kind's identity comes only from the one mint); got an attrset with no mark. A hand-written `{ kind = ...; options = ...; }` is not a kind value — take the kind from a schema (e.g. `schema.widget`).";
          normalizeKind =
            k:
            if k == null then
              null
            else if isSchemaKind k then
              projectedKindKey k
            else if builtins.isString k then
              throw "gen-select: adapters.registry.mkContext `kindFor` returned the kind name \"${k}\"; a kind name is a reference, and resolving it to its declaration needs the shared resolver. Return the kind value."
            else
              throw "gen-select: adapters.registry.mkContext `kindFor` expects a gen-schema kind value carrying a mint-backed mark (`__mint.minted`; a kind's identity comes only from the one mint); got ${
                if builtins.isAttrs k then "an attrset with no mark" else builtins.typeOf k
              }.";
        in
        # Force the kind-value guard when the caller relies on it (seq to WHNF): a
        # malformed `kind` argument throws as soon as the context is used.
        builtins.seq validatedKind {
          inherit parent inFlight;
          # Same __identity record (or null) as the scope adapter, merged last over the
          # passed-through datum. `kind` is the normalized kindFor result (default: the
          # constant registry kind); a malformed entryFor result surfaces at first id_hash
          # access, and does not block kind matching (kind never reads the entry).
          data =
            id:
            (data id)
            // {
              __identity =
                let
                  e = entryFor id;
                in
                if e == null then
                  null
                else
                  {
                    # See the scope adapter: explicit named throw at id_hash access (loud,
                    # observable), kind unaffected (it never reads the entry).
                    id_hash =
                      if e ? id_hash then
                        e.id_hash
                      else
                        throw "gen-select: entryFor returned a value without id_hash for node ${id}; a registry entry must carry id_hash.";
                    kind = normalizeKind (kindFor id);
                    entry = e;
                  };
            };
          children = id: builtins.filter (nid: parent nid == id) nodes;
          ancestors =
            id:
            let
              go =
                visited: nid:
                let
                  p = parent nid;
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
              p = parent id;
            in
            if p == null then
              [ ]
            else
              builtins.filter (cid: cid != id) (builtins.filter (nid: parent nid == p) nodes);
        }
      );
}
