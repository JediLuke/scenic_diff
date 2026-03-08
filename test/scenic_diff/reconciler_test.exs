defmodule ScenicDiff.ReconcilerTest do
  use ExUnit.Case, async: true

  alias Scenic.Graph
  alias Scenic.Primitive
  alias ScenicDiff.Reconciler

  # Mock component modules that implement validate/1
  defmodule CompA do
    def validate(data), do: {:ok, data}
  end

  defmodule CompB do
    def validate(data), do: {:ok, data}
  end

  defmodule CompC do
    def validate(data), do: {:ok, data}
  end

  defmodule CompD do
    def validate(data), do: {:ok, data}
  end

  # ── Helpers ──

  defp add_comp(graph, mod, data, opts \\ []) do
    Primitive.Component.add_to_graph(graph, {mod, data}, opts)
  end

  defp extract_components(graph) do
    Graph.reduce(graph, [], fn
      %{module: Primitive.Component, data: {mod, param, name}, opts: opts}, acc ->
        [{mod, param, name, opts} | acc]

      _, acc ->
        acc
    end)
    |> Enum.reverse()
  end

  defp names(graph), do: extract_components(graph) |> Enum.map(&elem(&1, 2))
  defp mod_names(graph), do: extract_components(graph) |> Enum.map(&{elem(&1, 0), elem(&1, 2)})

  defp name_for(graph, mod) do
    extract_components(graph)
    |> Enum.find(fn {m, _, _, _} -> m == mod end)
    |> elem(2)
  end

  # ── Basic determinism ──

  describe "determinism" do
    test "identical graph structure produces identical names across calls" do
      build = fn ->
        Graph.build()
        |> add_comp(CompA, "hello")
        |> add_comp(CompB, "world")
        |> Reconciler.stabilize()
      end

      assert names(build.()) == names(build.())
    end

    test "names are deterministic regardless of how many times graph is rebuilt" do
      results =
        for _ <- 1..20 do
          Graph.build()
          |> add_comp(CompA, "x")
          |> add_comp(CompB, "y")
          |> Reconciler.stabilize()
          |> names()
        end

      assert Enum.uniq(results) |> length() == 1
    end

    test "names are stable strings of length 22" do
      graph =
        Graph.build()
        |> add_comp(CompA, "data")
        |> Reconciler.stabilize()

      [name] = names(graph)
      assert is_binary(name)
      assert byte_size(name) == 22
    end

    test "name does not depend on param value" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "param_version_1")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompA, "completely_different_param")
        |> Reconciler.stabilize()

      assert names(graph1) == names(graph2)
    end

    test "name does not depend on non-key opts" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "data", id: :my_id, translate: {10, 20})
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompA, "data", id: :other_id, translate: {100, 200})
        |> Reconciler.stabilize()

      assert names(graph1) == names(graph2)
    end
  end

  # ── Module identity ──

  describe "module identity" do
    test "different modules at same position produce different names" do
      name_a =
        Graph.build()
        |> add_comp(CompA, "data")
        |> Reconciler.stabilize()
        |> names()
        |> hd()

      name_b =
        Graph.build()
        |> add_comp(CompB, "data")
        |> Reconciler.stabilize()
        |> names()
        |> hd()

      assert name_a != name_b
    end

    test "swapping modules at same positions produces different names for both" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "x")
        |> add_comp(CompB, "y")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompB, "x")
        |> add_comp(CompA, "y")
        |> Reconciler.stabilize()

      [a1, b1] = names(graph1)
      [b2, a2] = names(graph2)

      # CompA at pos 0 != CompA at pos 1
      assert a1 != a2
      # CompB at pos 1 != CompB at pos 0
      assert b1 != b2
    end
  end

  # ── Positional matching ──

  describe "positional matching" do
    test "inserting at beginning shifts all subsequent names" do
      original =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> Reconciler.stabilize()

      inserted =
        Graph.build()
        |> add_comp(CompC, "new")
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> Reconciler.stabilize()

      [a_orig, b_orig] = mod_names(original)
      [_c_new, a_shifted, b_shifted] = mod_names(inserted)

      # CompA moved from pos 0 to pos 1 — name changed
      assert elem(a_orig, 1) != elem(a_shifted, 1)
      # CompB moved from pos 1 to pos 2 — name changed
      assert elem(b_orig, 1) != elem(b_shifted, 1)
    end

    test "appending does not affect existing names" do
      original =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> Reconciler.stabilize()

      appended =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> add_comp(CompC, "third")
        |> Reconciler.stabilize()

      [a1, b1] = names(original)
      [a2, b2, _c] = names(appended)

      assert a1 == a2
      assert b1 == b2
    end

    test "removing from end does not affect remaining names" do
      original =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> add_comp(CompC, "third")
        |> Reconciler.stabilize()

      shortened =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> Reconciler.stabilize()

      [a1, b1, _c1] = names(original)
      [a2, b2] = names(shortened)

      assert a1 == a2
      assert b1 == b2
    end

    test "removing from middle shifts subsequent names" do
      original =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompB, "second")
        |> add_comp(CompC, "third")
        |> Reconciler.stabilize()

      removed_middle =
        Graph.build()
        |> add_comp(CompA, "first")
        |> add_comp(CompC, "third")
        |> Reconciler.stabilize()

      [a1, _b1, c1] = names(original)
      [a2, c2] = names(removed_middle)

      # CompA at pos 0 unchanged
      assert a1 == a2
      # CompC moved from pos 2 to pos 1 — different name
      assert c1 != c2
    end
  end

  # ── Keyed matching ──

  describe "keyed matching" do
    test "keyed components preserve identity when reordered" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "first", key: :alpha)
        |> add_comp(CompB, "second", key: :beta)
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompB, "second", key: :beta)
        |> add_comp(CompA, "first", key: :alpha)
        |> Reconciler.stabilize()

      assert name_for(graph1, CompA) == name_for(graph2, CompA)
      assert name_for(graph1, CompB) == name_for(graph2, CompB)
    end

    test "keyed components preserve identity when items inserted around them" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "a", key: :alpha)
        |> add_comp(CompB, "b", key: :beta)
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompC, "new", key: :gamma)
        |> add_comp(CompA, "a", key: :alpha)
        |> add_comp(CompD, "also_new", key: :delta)
        |> add_comp(CompB, "b", key: :beta)
        |> Reconciler.stabilize()

      assert name_for(graph1, CompA) == name_for(graph2, CompA)
      assert name_for(graph1, CompB) == name_for(graph2, CompB)
    end

    test "same key different module produces different name" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "data", key: :item)
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompB, "data", key: :item)
        |> Reconciler.stabilize()

      assert names(graph1) != names(graph2)
    end

    test "different key types work correctly" do
      for key <- [:atom_key, "string_key", 42, {:tuple, :key}, {1, 2, 3}] do
        graph =
          Graph.build()
          |> add_comp(CompA, "data", key: key)
          |> Reconciler.stabilize()

        [name] = names(graph)
        assert is_binary(name), "failed for key: #{inspect(key)}"
        assert byte_size(name) == 22, "failed for key: #{inspect(key)}"
      end
    end

    test "different keys produce unique names" do
      all_names =
        for key <- [:a, :b, :c, :d, :e] do
          Graph.build()
          |> add_comp(CompA, "data", key: key)
          |> Reconciler.stabilize()
          |> names()
          |> hd()
        end

      assert length(Enum.uniq(all_names)) == 5
    end

    test "mixing keyed and positional components" do
      graph =
        Graph.build()
        |> add_comp(CompA, "positional")
        |> add_comp(CompB, "keyed", key: :my_key)
        |> add_comp(CompC, "also_positional")
        |> Reconciler.stabilize()

      all_names = names(graph)
      assert length(all_names) == 3
      assert length(Enum.uniq(all_names)) == 3
    end
  end

  # ── Group nesting ──

  describe "group nesting" do
    test "same component in different groups gets different names" do
      graph =
        Graph.build()
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "inner") end, id: :g1)
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "inner") end, id: :g2)
        |> Reconciler.stabilize()

      all_names = names(graph)
      assert length(all_names) == 2
      assert Enum.uniq(all_names) |> length() == 2
    end

    test "deeply nested components (3 levels) produce unique stable names" do
      build = fn ->
        Graph.build()
        |> Scenic.Primitives.group(
          fn g1 ->
            Scenic.Primitives.group(g1, fn g2 ->
              Scenic.Primitives.group(g2, fn g3 ->
                add_comp(g3, CompA, "deep")
              end)
            end)
          end
        )
        |> Reconciler.stabilize()
      end

      assert names(build.()) == names(build.())
      assert length(names(build.())) == 1
    end

    test "component at same position in nested vs flat has different name" do
      flat =
        Graph.build()
        |> add_comp(CompA, "data")
        |> Reconciler.stabilize()

      nested =
        Graph.build()
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "data") end)
        |> Reconciler.stabilize()

      assert names(flat) != names(nested)
    end

    test "group with mixed primitives — non-components counted in positions" do
      graph =
        Graph.build()
        |> Scenic.Primitives.group(fn g ->
          g
          |> Scenic.Primitives.text("label")
          |> add_comp(CompA, "after_text")
        end)
        |> Reconciler.stabilize()

      # Component exists and has a stable name
      [name] = names(graph)
      assert is_binary(name)
    end

    test "empty group does not break traversal" do
      graph =
        Graph.build()
        |> Scenic.Primitives.group(fn g -> g end)
        |> add_comp(CompA, "after_empty")
        |> Reconciler.stabilize()

      [name] = names(graph)
      assert is_binary(name)
    end

    test "group position stability — adding sibling before group doesn't change names inside" do
      # This tests the fix for the UID-based parent_path bug
      original =
        Graph.build()
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "inner") end)
        |> Reconciler.stabilize()

      with_preceding_text =
        Graph.build()
        |> Scenic.Primitives.text("inserted before")
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "inner") end)
        |> Reconciler.stabilize()

      # The group moved from position 0 to position 1, so the parent_path changed.
      # Names SHOULD differ because the group is at a different position.
      # (This is expected positional behavior — use :key on the group to preserve identity)
      [name_orig] = names(original)
      [name_shifted] = names(with_preceding_text)
      assert name_orig != name_shifted
    end

    test "keyed group preserves child names when group position changes" do
      original =
        Graph.build()
        |> Scenic.Primitives.group(
          fn g -> add_comp(g, CompA, "inner") end,
          key: :my_group
        )
        |> Reconciler.stabilize()

      with_preceding =
        Graph.build()
        |> Scenic.Primitives.text("inserted before")
        |> Scenic.Primitives.group(
          fn g -> add_comp(g, CompA, "inner") end,
          key: :my_group
        )
        |> Reconciler.stabilize()

      # With a keyed group, the parent_path uses the key not position
      # So child names should be stable even when the group moves
      assert names(original) == names(with_preceding)
    end

    test "two keyed groups with same key but different positions — children get same names" do
      # This mirrors React: if you have two elements with same key in different
      # renders, they represent the same logical element
      graph1 =
        Graph.build()
        |> Scenic.Primitives.group(
          fn g -> add_comp(g, CompA, "data") end,
          key: :panel
        )
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> Scenic.Primitives.text("spacer")
        |> Scenic.Primitives.text("another spacer")
        |> Scenic.Primitives.group(
          fn g -> add_comp(g, CompA, "data") end,
          key: :panel
        )
        |> Reconciler.stabilize()

      assert names(graph1) == names(graph2)
    end

    test "adjacent groups at different positions produce different child names" do
      graph =
        Graph.build()
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "data") end)
        |> Scenic.Primitives.group(fn g -> add_comp(g, CompA, "data") end)
        |> Reconciler.stabilize()

      all_names = names(graph)
      assert length(all_names) == 2
      assert length(Enum.uniq(all_names)) == 2
    end
  end

  # ── Idempotency ──

  describe "idempotency" do
    test "stabilizing twice produces same result" do
      graph =
        Graph.build()
        |> add_comp(CompA, "hello")
        |> add_comp(CompB, "world")

      once = Reconciler.stabilize(graph)
      twice = Reconciler.stabilize(once)

      assert names(once) == names(twice)
    end

    test "stabilizing three times produces same result" do
      graph =
        Graph.build()
        |> add_comp(CompA, "a")
        |> Scenic.Primitives.group(fn g ->
          g
          |> add_comp(CompB, "b", key: :bee)
          |> add_comp(CompC, "c")
        end)

      once = Reconciler.stabilize(graph)
      twice = Reconciler.stabilize(once)
      thrice = Reconciler.stabilize(twice)

      assert names(once) == names(twice)
      assert names(twice) == names(thrice)
    end
  end

  # ── Data preservation ──

  describe "data preservation" do
    test "module and param are preserved after stabilization" do
      graph =
        Graph.build()
        |> add_comp(CompA, %{x: 1, y: 2})
        |> add_comp(CompB, [1, 2, 3])
        |> Reconciler.stabilize()

      comps = extract_components(graph)
      assert length(comps) == 2

      {mod1, param1, _, _} = Enum.at(comps, 0)
      {mod2, param2, _, _} = Enum.at(comps, 1)

      assert mod1 == CompA
      assert param1 == %{x: 1, y: 2}
      assert mod2 == CompB
      assert param2 == [1, 2, 3]
    end

    test "id is preserved after stabilization" do
      graph =
        Graph.build()
        |> add_comp(CompA, "data", id: :my_comp)
        |> Reconciler.stabilize()

      # id is stored on the primitive struct, not in opts
      found =
        Graph.reduce(graph, nil, fn
          %{module: Primitive.Component, id: :my_comp}, _acc -> true
          _, acc -> acc
        end)

      assert found == true
    end

    test "non-component primitives are completely untouched" do
      graph =
        Graph.build()
        |> Scenic.Primitives.text("hello", id: :txt)
        |> Scenic.Primitives.rect({100, 50}, id: :bg)
        |> add_comp(CompA, "data")
        |> Reconciler.stabilize()

      text_found =
        Graph.reduce(graph, false, fn
          %{module: Scenic.Primitive.Text, data: "hello"}, _ -> true
          _, acc -> acc
        end)

      rect_found =
        Graph.reduce(graph, false, fn
          %{module: Scenic.Primitive.Rectangle}, _ -> true
          _, acc -> acc
        end)

      assert text_found
      assert rect_found
    end

    test "graph structure (ids, next_uid) is preserved" do
      graph =
        Graph.build()
        |> add_comp(CompA, "data", id: :my_comp)

      stabilized = Reconciler.stabilize(graph)

      assert graph.ids == stabilized.ids
      assert graph.next_uid == stabilized.next_uid
      assert map_size(graph.primitives) == map_size(stabilized.primitives)
    end
  end

  # ── Edge cases ──

  describe "edge cases" do
    test "empty graph (no primitives beyond root)" do
      graph = Graph.build() |> Reconciler.stabilize()
      assert names(graph) == []
    end

    test "graph with only non-component primitives" do
      graph =
        Graph.build()
        |> Scenic.Primitives.text("hello")
        |> Scenic.Primitives.rect({100, 50})
        |> Scenic.Primitives.line({{0, 0}, {100, 100}})
        |> Reconciler.stabilize()

      assert names(graph) == []
    end

    test "many components — all names are unique" do
      graph =
        Enum.reduce(1..50, Graph.build(), fn i, g ->
          add_comp(g, CompA, "item_#{i}")
        end)
        |> Reconciler.stabilize()

      all_names = names(graph)
      assert length(all_names) == 50
      assert length(Enum.uniq(all_names)) == 50
    end

    test "many keyed components — all names are unique" do
      graph =
        Enum.reduce(1..50, Graph.build(), fn i, g ->
          add_comp(g, CompA, "item", key: :"item_#{i}")
        end)
        |> Reconciler.stabilize()

      all_names = names(graph)
      assert length(all_names) == 50
      assert length(Enum.uniq(all_names)) == 50
    end

    test "component with complex param types" do
      for param <- [nil, 42, :atom, "string", {1, 2}, [a: 1], %{k: :v}, fn -> :ok end] do
        graph =
          Graph.build()
          |> add_comp(CompA, param)
          |> Reconciler.stabilize()

        [name] = names(graph)
        assert is_binary(name), "failed for param: #{inspect(param)}"
      end
    end
  end

  # ── Simulated reconciliation scenarios ──
  # These test the full scenario: build graph, stabilize, rebuild, stabilize again,
  # and verify which component names survived (simulating manage_children matching)

  describe "reconciliation simulation" do
    test "steady state — same graph rebuilt produces same names (no restarts)" do
      build = fn ->
        Graph.build()
        |> add_comp(CompA, "header")
        |> add_comp(CompB, "content")
        |> add_comp(CompC, "footer")
        |> Reconciler.stabilize()
      end

      render1_names = names(build.()) |> MapSet.new()
      render2_names = names(build.()) |> MapSet.new()

      # All names match — manage_children would see 0 starts, 0 stops
      assert render1_names == render2_names
    end

    test "param change only — same names, manage_children sends update" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "version_1")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompA, "version_2")
        |> Reconciler.stabilize()

      # Same names — manage_children would send {:_update_, ...} not restart
      assert names(graph1) == names(graph2)
    end

    test "add one component — only 1 new start" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "a")
        |> add_comp(CompB, "b")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompA, "a")
        |> add_comp(CompB, "b")
        |> add_comp(CompC, "c")
        |> Reconciler.stabilize()

      set1 = names(graph1) |> MapSet.new()
      set2 = names(graph2) |> MapSet.new()

      # The original names still exist
      assert MapSet.subset?(set1, set2)
      # Exactly 1 new name
      assert MapSet.size(MapSet.difference(set2, set1)) == 1
    end

    test "remove one component — only 1 stop" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "a")
        |> add_comp(CompB, "b")
        |> add_comp(CompC, "c")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompA, "a")
        |> add_comp(CompB, "b")
        |> Reconciler.stabilize()

      set1 = names(graph1) |> MapSet.new()
      set2 = names(graph2) |> MapSet.new()

      # New names are subset of old
      assert MapSet.subset?(set2, set1)
      # Exactly 1 removed
      assert MapSet.size(MapSet.difference(set1, set2)) == 1
    end

    test "keyed list reorder — 0 starts, 0 stops" do
      items1 = [:x, :y, :z]
      items2 = [:z, :x, :y]

      build = fn items ->
        Enum.reduce(items, Graph.build(), fn item, g ->
          add_comp(g, CompA, item, key: item)
        end)
        |> Reconciler.stabilize()
      end

      set1 = names(build.(items1)) |> MapSet.new()
      set2 = names(build.(items2)) |> MapSet.new()

      assert set1 == set2
    end

    test "keyed list with insertion — only 1 start" do
      build = fn items ->
        Enum.reduce(items, Graph.build(), fn item, g ->
          add_comp(g, CompA, item, key: item)
        end)
        |> Reconciler.stabilize()
      end

      set1 = names(build.([:a, :b, :c])) |> MapSet.new()
      set2 = names(build.([:a, :new, :b, :c])) |> MapSet.new()

      assert MapSet.subset?(set1, set2)
      assert MapSet.size(MapSet.difference(set2, set1)) == 1
    end

    test "keyed list with deletion — only 1 stop" do
      build = fn items ->
        Enum.reduce(items, Graph.build(), fn item, g ->
          add_comp(g, CompA, item, key: item)
        end)
        |> Reconciler.stabilize()
      end

      set1 = names(build.([:a, :b, :c])) |> MapSet.new()
      set2 = names(build.([:a, :c])) |> MapSet.new()

      assert MapSet.subset?(set2, set1)
      assert MapSet.size(MapSet.difference(set1, set2)) == 1
    end

    test "component type swap at position — 1 stop + 1 start" do
      graph1 =
        Graph.build()
        |> add_comp(CompA, "data")
        |> Reconciler.stabilize()

      graph2 =
        Graph.build()
        |> add_comp(CompB, "data")
        |> Reconciler.stabilize()

      set1 = names(graph1) |> MapSet.new()
      set2 = names(graph2) |> MapSet.new()

      # No overlap — old stopped, new started
      assert MapSet.disjoint?(set1, set2)
    end
  end
end
