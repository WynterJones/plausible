defmodule Plausible.WynterProvisioning do
  @moduledoc """
  Self-hosted bootstrap and private site provisioning helpers for wynter.ai.
  """

  use Plausible
  use Plausible.Repo

  import Ecto.Query
  require Logger

  alias Plausible.Auth
  alias Plausible.Site
  alias Plausible.Sites
  alias Plausible.Teams

  @app :plausible
  @start_apps [:ssl, :postgrex, :ecto, :crypto, :bcrypt_elixir]

  def config do
    Application.get_env(@app, :wynter_provisioning, [])
  end

  def bootstrap_from_env do
    ensure_repo_started()

    cfg = config()
    email = presence(cfg[:owner_email])
    password = presence(cfg[:owner_password])
    name = presence(cfg[:owner_name]) || "Wynter Jones"

    cond do
      Repo.exists?(Auth.User) ->
        Logger.info("[wynter] Owner user already exists; skipping bootstrap")
        :ok

      is_nil(email) or is_nil(password) ->
        Logger.info(
          "[wynter] WYNTER_OWNER_EMAIL or WYNTER_OWNER_PASSWORD not set; skipping bootstrap"
        )

        :skipped

      true ->
        {:ok, _user} =
          Repo.transaction(fn ->
            changeset =
              Auth.User.new(%{
                "name" => name,
                "email" => email,
                "password" => password,
                "password_confirmation" => password
              })
              |> Ecto.Changeset.put_change(:email_verified, true)

            user = Repo.insert!(changeset)
            {:ok, _team} = Teams.get_or_create(user)
            Logger.info("[wynter] Bootstrapped verified owner account for #{email}")
            user
          end)

        :ok
    end
  end

  def ensure_stats_api_key(name \\ "wynter-analytics-cli") do
    ensure_repo_started()

    case ensure_owner_and_team() do
      {:ok, user, team} ->
        key = :crypto.strong_rand_bytes(48) |> Base.url_encode64(padding: false)

        case Auth.create_stats_api_key(user, team, name, key) do
          {:ok, _api_key} ->
            IO.puts("WYNTER_STATS_API_KEY=#{key}")
            {:ok, key}

          {:error, reason} ->
            raise "Failed to create Stats API key: #{inspect(reason)}"
        end

      {:error, reason} ->
        raise "Cannot create Stats API key: #{inspect(reason)}"
    end
  end

  def list_sites do
    from(s in Site.regular(),
      order_by: [asc: s.domain],
      select: %{domain: s.domain, timezone: s.timezone, inserted_at: s.inserted_at}
    )
    |> Repo.all()
  end

  def ensure_site(raw_domain, opts \\ []) do
    with {:ok, domain} <- normalize_domain(raw_domain) do
      timezone = presence(Keyword.get(opts, :timezone)) || default_timezone()

      case Sites.get_by_domain(domain) do
        %Site{} = existing ->
          {:ok, :existing, existing}

        nil ->
          with {:ok, user, team} <- ensure_owner_and_team(),
               {:ok, %{site: site}} <-
                 Sites.create(user, %{"domain" => domain, "timezone" => timezone}, team) do
            maybe_warm_site_caches(site)
            {:ok, :created, site}
          else
            {:error, _step, reason, _changes} -> {:error, reason}
            {:error, reason} -> {:error, reason}
          end
      end
    end
  end

  def normalize_domain(raw) when is_binary(raw) do
    trimmed = raw |> String.trim() |> String.downcase()

    host =
      if String.contains?(trimmed, "://") do
        URI.parse(trimmed).host || ""
      else
        trimmed
        |> String.split("/", parts: 2)
        |> List.first()
        |> String.split(":", parts: 2)
        |> List.first()
      end

    normalized =
      host
      |> String.trim()
      |> String.trim_trailing(".")
      |> String.replace_leading("www.", "")

    if normalized != "" and String.contains?(normalized, ".") and
         not String.contains?(normalized, [" ", "\t", "\n", "/"]) do
      {:ok, normalized}
    else
      {:error, :invalid_domain}
    end
  end

  def normalize_domain(_), do: {:error, :invalid_domain}

  defp ensure_owner_and_team do
    owner_email = presence(config()[:owner_email])

    user =
      if owner_email do
        Repo.get_by(Auth.User, email: owner_email)
      end || Repo.one(from(u in Auth.User, order_by: [asc: u.id], limit: 1))

    case user do
      nil ->
        {:error, :no_owner_user}

      %Auth.User{} = owner ->
        case Teams.get_by_owner(owner) do
          {:ok, team} ->
            {:ok, owner, team}

          {:error, :multiple_teams} ->
            team =
              Repo.one!(
                from(tm in Teams.Membership,
                  inner_join: t in assoc(tm, :team),
                  where: tm.user_id == ^owner.id and tm.role == :owner,
                  order_by: [asc: t.id],
                  limit: 1,
                  select: t
                )
              )

            {:ok, owner, team}

          {:error, :no_team} ->
            with {:ok, team} <- Teams.get_or_create(owner) do
              {:ok, owner, team}
            end
        end
    end
  end

  defp maybe_warm_site_caches(site) do
    if Plausible.Cache.enabled?() and :ets.whereis(Plausible.Site.Cache.name()) != :undefined do
      Plausible.Site.Cache.refresh_updated_recently()
    end

    if Plausible.Cache.enabled?() and :ets.whereis(:tracker_script_cache) != :undefined do
      PlausibleWeb.Tracker.get_or_create_tracker_script_configuration(site, %{
        installation_type: "manual",
        outbound_links: true,
        tagged_events: true
      })
    end

    :ok
  end

  defp ensure_repo_started do
    :ok = Application.ensure_loaded(@app)
    Enum.each(@start_apps, &Application.ensure_all_started/1)

    if Process.whereis(Plausible.Repo) == nil do
      {:ok, _pid} = Plausible.Repo.start_link(pool_size: 2)
    end

    :ok
  end

  defp default_timezone do
    presence(config()[:default_timezone]) || "America/Toronto"
  end

  defp presence(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp presence(_), do: nil
end
