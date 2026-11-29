defmodule Ytarr.ImportsTest do
  use Ytarr.DataCase, async: false

  alias Ytarr.Imports

  test "uses configured queue options before an importer producer is running" do
    original = Application.fetch_env!(:ytarr, Oban)
    on_exit(fn -> Application.put_env(:ytarr, Oban, original) end)

    Application.put_env(
      :ytarr,
      Oban,
      Keyword.put(original, :queues, video_importer: [limit: 3])
    )

    assert Imports.queue_concurrency() == 3
  end
end
