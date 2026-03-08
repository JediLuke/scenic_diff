defmodule ScenicDiff.Key do
  @moduledoc """
  Resolves the reconciliation key for a primitive.

  Every primitive in the graph needs an identity for reconciliation.
  This module determines that identity from two possible sources:

  ## Keyed identity (`:key` option)

  If the primitive has a `:key` in its opts, that key is used directly.
  This is analogous to React's `key` prop. Use it for dynamic lists
  where items can be reordered, inserted, or deleted:

      Enum.each(items, fn item ->
        TodoItem.add_to_graph(graph, item.data, key: {:todo, item.id})
      end)

  With keyed identity, the component process survives reordering —
  ScenicDiff matches by key regardless of position.

  ## Positional identity (fallback)

  If no `:key` is present, the primitive's index within its parent
  group is used. This is fine for static layouts where the structure
  doesn't change between renders:

      graph
      |> Header.add_to_graph(header_data)    # position 0
      |> Sidebar.add_to_graph(sidebar_data)  # position 1
      |> Content.add_to_graph(content_data)  # position 2

  ## When to use keys

  - **Static layout** (components don't move): no keys needed
  - **Dynamic list** (items added/removed/reordered): use keys
  - **Conditional rendering** (component may or may not appear): use keys
    if you want to avoid restarting subsequent components when the
    conditional one toggles

  ## Key types

  Keys can be any Erlang term: atoms, strings, integers, tuples, etc.

      key: :my_component
      key: "user_123"
      key: 42
      key: {:panel, :left}

  ## This module is also used for groups

  Groups can have keys too. A keyed group's children will maintain stable
  identities even if the group's position within its parent changes:

      group(fn g -> ... end, key: :sidebar)
  """

  alias Scenic.Primitive

  @doc """
  Resolve the identity key for a primitive.

  Returns `{:keyed, key}` if the primitive has a `:key` option,
  or `{:positional, index}` if it doesn't.

  ## Parameters

  - `primitive` — the Scenic primitive struct
  - `position_index` — the primitive's index within its parent group

  ## Examples

      iex> prim = %Scenic.Primitive{opts: [key: :my_key], module: nil, data: nil}
      iex> ScenicDiff.Key.resolve(prim, 5)
      {:keyed, :my_key}

      iex> prim = %Scenic.Primitive{opts: [], module: nil, data: nil}
      iex> ScenicDiff.Key.resolve(prim, 3)
      {:positional, 3}
  """
  @spec resolve(Primitive.t(), non_neg_integer()) ::
          {:positional, non_neg_integer()} | {:keyed, any()}
  def resolve(%Primitive{opts: opts}, position_index) do
    case Keyword.get(opts, :key) do
      nil -> {:positional, position_index}
      key -> {:keyed, key}
    end
  end
end
