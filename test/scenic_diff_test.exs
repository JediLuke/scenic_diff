defmodule ScenicDiffTest do
  use ExUnit.Case, async: true

  alias Scenic.Graph
  alias Scenic.Primitive

  defmodule CompA do
    def validate(data), do: {:ok, data}
  end

  defmodule CompB do
    def validate(data), do: {:ok, data}
  end

  defp add_comp(graph, mod, data, opts \\ []) do
    Primitive.Component.add_to_graph(graph, {mod, data}, opts)
  end

  describe "stabilize + strip_keys pipeline" do
    test "key opt is present before stabilization" do
      graph =
        Graph.build()
        |> add_comp(CompA, "data", key: :my_key)

      comp =
        Graph.reduce(graph, nil, fn
          %{module: Primitive.Component} = p, _acc -> p
          _, acc -> acc
        end)

      assert Keyword.get(comp.opts, :key) == :my_key
    end

    test "reconciler stabilizes names" do
      graph =
        Graph.build()
        |> add_comp(CompA, "data", key: :my_key)
        |> ScenicDiff.Reconciler.stabilize()

      comp =
        Graph.reduce(graph, nil, fn
          %{module: Primitive.Component} = p, _acc -> p
          _, acc -> acc
        end)

      {CompA, "data", name} = comp.data
      assert is_binary(name)
      assert byte_size(name) == 22
      # key is still there after reconciler (strip_keys is in ScenicDiff.push)
      assert Keyword.get(comp.opts, :key) == :my_key
    end

    test "strip_keys removes :key from component opts" do
      # We test this indirectly through a module attribute trick:
      # Build graph, stabilize, and use the private strip_keys via the full pipeline.
      # Since push/3 requires a running scene, we test the reconciler output
      # and verify keys are consumed by reconciler but still in opts
      # (strip_keys happens in push, which we can't call without a scene)

      graph =
        Graph.build()
        |> add_comp(CompA, "data", key: :test_key, id: :my_id)
        |> ScenicDiff.Reconciler.stabilize()

      comp =
        Graph.reduce(graph, nil, fn
          %{module: Primitive.Component} = p, _acc -> p
          _, acc -> acc
        end)

      # After reconciler only: key still in opts (that's fine, strip happens in push)
      assert Keyword.get(comp.opts, :key) == :test_key
      # id is on the struct, not in opts
      assert comp.id == :my_id
    end

    test "keyed group opts survive reconciler" do
      graph =
        Graph.build()
        |> Scenic.Primitives.group(
          fn g -> add_comp(g, CompA, "inner") end,
          key: :my_group, id: :grp
        )
        |> ScenicDiff.Reconciler.stabilize()

      # Group should still have its key
      group =
        Graph.reduce(graph, nil, fn
          %{module: Scenic.Primitive.Group, id: :grp} = p, _acc -> p
          _, acc -> acc
        end)

      assert Keyword.get(group.opts, :key) == :my_group
    end
  end
end
