# ScenicDiff

Automatic graph reconciliation for [Scenic](https://github.com/ScenicFramework/scenic). Write your UI as a pure function from state to graph, and ScenicDiff ensures only the components that actually changed get restarted.

## The Problem

In Scenic, each Component is a GenServer process. Every time you call `Graph.build()`, each component gets a **random name**. When `push_graph` runs `manage_children`, it matches old vs new components by name — random names mean nothing matches, so **every component process is killed and restarted on every render**.

This forces developers to manually use `Graph.modify/3` and check whether components already exist before adding them, which is tedious and error-prone.

## The Solution

ScenicDiff assigns **deterministic names** to components based on their position in the graph tree (`{parent_path, module, key}`). Scenic's existing `manage_children` then works correctly:

- **Same component at same position** → updated via `{:_update_, params, opts}` message (process stays alive)
- **New component** → started
- **Removed component** → stopped
- **Reordered component** (with `:key`) → preserved

## Quick Start

```elixir
# Add to mix.exs
{:scenic_diff, path: "../scenic_diff"}
```

Replace `push_graph` with `ScenicDiff.push`:

```elixir
defmodule MyScene do
  use Scenic.Scene
  import Scenic.Primitives

  def init(scene, _params, _opts) do
    graph = render(%{count: 0})
    scene = ScenicDiff.push(scene, graph)
    {:ok, scene |> assign(count: 0)}
  end

  def handle_info(:increment, scene) do
    count = scene.assigns.count + 1
    graph = render(%{count: count})
    scene = ScenicDiff.push(scene, graph)
    {:noreply, scene |> assign(count: count)}
  end

  # Pure function: state → graph
  defp render(state) do
    Graph.build()
    |> text("Count: #{state.count}")
    |> MyButton.add_to_graph(%{label: "+"}, id: :inc)
  end
end
```

`MyButton` is a Component (a GenServer process). Without ScenicDiff, it would be killed and restarted every time `render` is called. With ScenicDiff, it stays alive and receives `{:_update_, new_params, opts}`.

## Keys for Dynamic Lists

For lists where items can be reordered, inserted, or deleted:

```elixir
Enum.reduce(todos, graph, fn todo, g ->
  TodoItem.add_to_graph(g, todo.data,
    key: {:todo, todo.id},        # ScenicDiff: component identity
    id: {:todo_item, todo.id}     # Scenic: event routing
  )
end)
```

Without `:key`, inserting at the beginning of a list causes all subsequent components to restart (positional matching). With `:key`, components are matched by key regardless of position — reordering, insertion, and deletion work with zero unnecessary restarts.

## How It Works

1. You call `ScenicDiff.push(scene, graph)`
2. The reconciler walks the graph tree
3. For each Component primitive, it computes:
   - **parent_path**: chain of ancestor groups, each identified by position or key
   - **key**: `opts[:key]` or positional index within parent
   - **name**: `sha256({parent_path, module, key})` truncated to 22 chars
4. Random names are replaced with deterministic names
5. `:key` opts are stripped (Scenic doesn't know about them)
6. The graph is passed to `Scenic.Scene.push_graph/2`

Scenic's `manage_children` now sees stable names and correctly decides what to start, stop, and update.

## Comparison to React

| Concept | React | ScenicDiff |
|---------|-------|-----------|
| Component identity | Element type + position | Module + position |
| Override position | `key` prop | `:key` opt |
| Same type, same position | Re-render (update) | Send `{:_update_, ...}` |
| Different type, same position | Unmount + mount | Stop + start |
| `key` stable across siblings | Yes | Yes |

## API Reference

### `ScenicDiff.push(scene, graph)`

Stabilize names and push. Drop-in replacement for `push_graph/2`.

### `ScenicDiff.push(scene, graph, id)`

Same, but for named graph slots (Scenic supports multiple graphs per scene).

### `ScenicDiff.Reconciler.stabilize(graph)`

Low-level: walk graph and replace names. Returns modified graph. Does not push. Useful for testing.

### `:key` option

Add to `add_to_graph` opts. Consumed by ScenicDiff, stripped before Scenic sees it.

```elixir
MyComp.add_to_graph(graph, data, key: :unique_id)
```

Works on both components and groups. A keyed group's children maintain stable names even when the group's position changes.

## Testing

```
$ mix test
57 tests, 0 failures
```

Tests cover: determinism, idempotency, positional matching, keyed matching, group nesting, data preservation, edge cases, and reconciliation simulation (verifying correct start/stop/update counts).
