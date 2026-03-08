defmodule ScenicDiff.Reconciler do
  @moduledoc """
  The core reconciliation engine. Walks a Scenic graph tree and replaces
  random component names with deterministic ones.

  ## Why this exists

  Scenic's `Primitive.Component.validate/1` generates a random 16-byte name
  for every component every time a graph is built:

      def validate({mod, param}) do
        name = :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)
        validate({mod, param, name})
      end

  When `push_graph` calls `manage_children`, it matches old vs new components
  **by name**. Random names mean nothing matches — every component is killed
  and restarted on every render.

  ## The algorithm

  We walk the graph tree and for each Component primitive, compute a
  deterministic name from three inputs:

  1. **parent_path** — the chain of ancestor groups, each identified by its
     own key or positional index. Example: `[{:group, {:positional, 0}},
     {:group, {:keyed, :sidebar}}]`

  2. **module** — the component module (e.g., `MyApp.TodoItem`)

  3. **key** — either `opts[:key]` (explicit) or `{:positional, index}`
     (implicit, based on position within parent group)

  The name is `sha256({parent_path, module, key})` truncated to 22 URL-safe
  base64 characters. This gives us:

  - **Determinism**: Same structure → same names → no unnecessary restarts
  - **Uniqueness**: Different path/module/key → different name → separate processes
  - **Idempotency**: Stabilizing an already-stabilized graph produces the same result

  ## Why parent_path uses position/key, not UIDs

  Scenic assigns sequential integer UIDs to primitives during graph building.
  These UIDs change whenever the graph structure changes (e.g., inserting a
  text primitive before a group shifts all subsequent UIDs). An earlier version
  of this code used UIDs in the parent_path, which made names unstable —
  adding a text element would cause all components in subsequent groups to
  restart. The fix was to identify groups by their position within their parent
  (or by their `:key` option), not by their UID.

  ## Comparison to React

  This algorithm mirrors React's reconciliation heuristics:

  | React | ScenicDiff |
  |-------|-----------|
  | Same element type at same position → update | Same module at same position → update |
  | Different element type → unmount + mount | Different module → stop + start |
  | `key` prop overrides positional matching | `:key` opt overrides positional matching |
  | Key stable across siblings | Key stable within parent group |

  Like React, positional matching means inserting at the beginning of a list
  causes cascading "restarts" of all subsequent items. Use `:key` for lists.

  ## Example

      graph = Graph.build()
      |> TodoItem.add_to_graph(item1, key: {:todo, 1})  # name = hash(path, TodoItem, {:keyed, {:todo, 1}})
      |> TodoItem.add_to_graph(item2, key: {:todo, 2})  # name = hash(path, TodoItem, {:keyed, {:todo, 2}})

      # After stabilize, these names are deterministic.
      # On next render, if the list is [item2, item1], the keyed names
      # still match — processes survive, just get {:_update_, ...}
  """

  alias Scenic.Graph
  alias Scenic.Primitive

  @doc """
  Stabilize all component names in the graph.

  Walks the graph tree starting from the root (UID 0), and for each
  Component primitive, replaces its random name with a deterministic one.

  This function is pure — it takes a graph and returns a modified graph.
  It does not interact with any processes or side-effect systems.

  ## How Scenic graphs are structured

  A Scenic `Graph` is a map of `uid => Primitive` structs. The root is
  always UID 0 and is always a Group. Groups contain ordered lists of child
  UIDs. Components are leaves (they spawn separate scenes with their own
  graphs). Other primitives (text, rect, etc.) are also leaves but don't
  need name stabilization.

  The walk traverses:
  ```
  Root Group (uid 0)
  ├── Text (uid 1) — skipped
  ├── Group (uid 2) — recurse into children
  │   ├── Component (uid 3) — stabilize name
  │   └── Component (uid 4) — stabilize name
  └── Component (uid 5) — stabilize name
  ```
  """
  @spec stabilize(Graph.t()) :: Graph.t()
  def stabilize(%Graph{} = graph) do
    walk(graph, 0, [], 0)
  end

  # Walk the graph tree recursively.
  #
  # - graph: the graph being modified (threaded through as accumulator)
  # - uid: the current primitive's UID in graph.primitives
  # - parent_path: list of ancestor group identifiers, e.g.
  #     [{:group, {:positional, 0}}, {:group, {:keyed, :sidebar}}]
  # - position: this primitive's index within its parent group's child list
  defp walk(graph, uid, parent_path, position) do
    prim = graph.primitives[uid]

    case prim do
      # Safety: if the UID doesn't exist in the graph, return unchanged.
      nil ->
        graph

      # Groups: recurse into children. The group's own position/key becomes
      # part of the parent_path for all descendants.
      %{module: Scenic.Primitive.Group} ->
        group_key = ScenicDiff.Key.resolve(prim, position)
        child_path = parent_path ++ [{:group, group_key}]
        child_uids = Primitive.get(prim)

        child_uids
        |> Enum.with_index()
        |> Enum.reduce(graph, fn {child_uid, idx}, acc ->
          walk(acc, child_uid, child_path, idx)
        end)

      # Components: replace the random name with a deterministic one.
      # The component's data is a 3-tuple: {module, param, name}.
      # We keep module and param, replace name.
      %{module: Scenic.Primitive.Component, data: {mod, param, _random_name}} ->
        key = ScenicDiff.Key.resolve(prim, position)
        name = deterministic_name(parent_path, mod, key)

        updated_prim = %{prim | data: {mod, param, name}}
        updated_primitives = Map.put(graph.primitives, uid, updated_prim)
        %{graph | primitives: updated_primitives}

      # All other primitives (Text, Rectangle, Line, etc.): no action needed.
      # These don't spawn processes, so they don't need stable names.
      _ ->
        graph
    end
  end

  # Generate a deterministic 22-character name from the identity triple.
  #
  # Why 22 characters? Scenic's random names are 22 chars (16 bytes
  # base64-encoded). We match this length for compatibility. SHA-256
  # gives us 256 bits of input → extremely low collision probability.
  #
  # The name deliberately does NOT include the param value. This is critical:
  # if the name depended on params, changing a component's data would change
  # its name, causing manage_children to stop the old process and start a new
  # one instead of sending {:_update_, new_params, opts}.
  defp deterministic_name(parent_path, module, key) do
    {parent_path, module, key}
    |> :erlang.term_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.url_encode64(padding: false)
    |> binary_part(0, 22)
  end
end
