defmodule ScenicDiff.KeyTest do
  use ExUnit.Case, async: true

  alias ScenicDiff.Key

  defp prim_with_opts(opts) do
    %Scenic.Primitive{
      module: Scenic.Primitive.Component,
      data: {SomeModule, "data", "name"},
      opts: opts
    }
  end

  test "resolves positional when no :key opt" do
    assert Key.resolve(prim_with_opts([]), 5) == {:positional, 5}
  end

  test "resolves positional when :key is nil" do
    assert Key.resolve(prim_with_opts(key: nil), 5) == {:positional, 5}
  end

  test "resolves keyed with atom key" do
    assert Key.resolve(prim_with_opts(key: :my_key), 5) == {:keyed, :my_key}
  end

  test "resolves keyed with string key" do
    assert Key.resolve(prim_with_opts(key: "my_key"), 5) == {:keyed, "my_key"}
  end

  test "resolves keyed with integer key" do
    assert Key.resolve(prim_with_opts(key: 42), 5) == {:keyed, 42}
  end

  test "resolves keyed with tuple key" do
    assert Key.resolve(prim_with_opts(key: {:item, 3}), 0) == {:keyed, {:item, 3}}
  end

  test "position argument is ignored when key is present" do
    assert Key.resolve(prim_with_opts(key: :k), 0) == Key.resolve(prim_with_opts(key: :k), 99)
  end

  test "different positions produce different results when no key" do
    assert Key.resolve(prim_with_opts([]), 0) != Key.resolve(prim_with_opts([]), 1)
  end
end
