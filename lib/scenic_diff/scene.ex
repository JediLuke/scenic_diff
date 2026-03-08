defmodule ScenicDiff.Scene do
  @moduledoc """
  Optional convenience macro for React-style rendering with ScenicDiff.

  Provides `render_and_push/1` which calls your `render/1` function with
  the scene's assigns and pushes the result through ScenicDiff.

  ## Usage

      defmodule MyApp.Scene.Home do
        use ScenicDiff.Scene

        @impl Scenic.Scene
        def init(scene, _param, _opts) do
          scene =
            scene
            |> assign(count: 0)
            |> render_and_push()

          {:ok, scene}
        end

        @impl GenServer
        def handle_info(:increment, scene) do
          scene =
            scene
            |> assign(count: scene.assigns.count + 1)
            |> render_and_push()

          {:noreply, scene}
        end

        # Pure function: assigns → Graph
        def render(assigns) do
          Graph.build()
          |> text("Count: \#{assigns.count}", id: :counter)
          |> MyButton.add_to_graph(%{label: "+"}, id: :inc_btn)
        end
      end

  ## What this macro does

  `use ScenicDiff.Scene` is equivalent to:

      use Scenic.Scene
      import Scenic.Primitives
      import Scenic.Components

  Plus it defines `render_and_push/1` (and `render_and_push/2` with a
  graph id) which:

  1. Calls `render(scene.assigns)` to get a new graph
  2. Passes it through `ScenicDiff.push/3` for reconciliation

  ## When NOT to use this macro

  If you need more control over what goes into the render function (e.g.,
  passing local variables that aren't in assigns), just call `ScenicDiff.push/2`
  directly:

      graph = render(state, input_buffer)
      scene = ScenicDiff.push(scene, graph)

  This is what the todo_app example does — the `render/2` function takes
  both the state and the input buffer as arguments.
  """

  defmacro __using__(opts) do
    quote do
      use Scenic.Scene, unquote(opts)
      import Scenic.Primitives
      import Scenic.Components

      @doc false
      def render_and_push(scene, id \\ nil) do
        graph = render(scene.assigns)
        ScenicDiff.push(scene, graph, id)
      end
    end
  end
end
