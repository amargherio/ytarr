defmodule Ytarr.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    # Attach Oban telemetry logger (this is not a child spec, just setup)
    :ok = Oban.Telemetry.attach_default_logger()

    # Keep download state actionable if Oban cannot run or removes a queued download.
    :ok =
      :telemetry.attach_many(
        "video-downloader-reset-handler",
        [
          [:oban, :job, :exception],
          [:oban, :job, :stop],
          [:oban, :engine, :cancel_job, :stop],
          [:oban, :engine, :cancel_all_jobs, :stop],
          [:oban, :engine, :delete_job, :stop],
          [:oban, :engine, :delete_all_jobs, :stop]
        ],
        &Ytarr.ObanWorkers.VideoDownloaderTelemetry.handle_event/4,
        %{}
      )

    :ok =
      :telemetry.attach_many(
        "video-importer-recovery-handler",
        [
          [:oban, :job, :exception],
          [:oban, :job, :stop],
          [:oban, :engine, :cancel_job, :stop],
          [:oban, :engine, :cancel_all_jobs, :stop],
          [:oban, :engine, :delete_job, :stop],
          [:oban, :engine, :delete_all_jobs, :stop]
        ],
        &Ytarr.ObanWorkers.VideoImporterTelemetry.handle_event/4,
        %{}
      )

    children = [
      YtarrWeb.Telemetry,
      Ytarr.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:ytarr, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:ytarr, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Ytarr.PubSub},
      # Starting the HTTP client for Req
      {Finch, name: Ytarr.Finch},
      # Load settings from environment variables into database (runs once at startup)
      Ytarr.Settings.StartupLoader,
      # Registry used for caching/storing singleton service processes (e.g. YouTube client)
      {Registry, keys: :unique, name: Ytarr.Services.Registry},
      Ytarr.Services.YouTube.ClientSupervisor,
      # YouTube API quota tracker (must start after Repo for persistence)
      Ytarr.Services.YouTube.QuotaTracker,
      # Download progress tracker (must start before Oban so it's ready for job events)
      Ytarr.Downloads.Tracker,
      # Reconcile stale importer ownership before Oban can execute any producer work.
      Ytarr.Imports.Reconciler,
      # Start Oban for background job processing
      {Oban, Application.fetch_env!(:ytarr, Oban)},
      # Image cache (in-memory layer backed by filesystem)
      Ytarr.Cache.ImageCache,
      # Start to serve requests, typically the last entry
      YtarrWeb.Endpoint,
      {AshAuthentication.Supervisor, [otp_app: :ytarr]}
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Ytarr.Supervisor]

    case Supervisor.start_link(children, opts) do
      {:ok, _pid} = result ->
        schedule_initial_batch_sync()
        result

      {:error, _reason} = error ->
        error
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    YtarrWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end

  defp schedule_initial_batch_sync do
    # Schedule the first batch sync with a 2-minute delay to let the app fully boot
    %{"initial_sync" => true}
    |> Ytarr.ObanWorkers.BatchSyncWorker.new(schedule_in: 120)
    |> Oban.insert()

    # Replace any successor queued by the previous interval before this boot.
    Ytarr.ObanWorkers.BatchSyncWorker.reschedule_sync()
  end
end
