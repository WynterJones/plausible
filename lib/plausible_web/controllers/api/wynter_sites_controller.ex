defmodule PlausibleWeb.Api.WynterSitesController do
  use PlausibleWeb, :controller

  alias Plausible.WynterProvisioning

  plug :require_provision_token

  def index(conn, _params) do
    sites = WynterProvisioning.list_sites()
    json(conn, %{sites: sites})
  end

  def create(conn, %{"domains" => domains} = params) when is_list(domains) do
    timezone = params["timezone"]

    results =
      Enum.map(domains, fn domain ->
        case WynterProvisioning.ensure_site(domain, timezone: timezone) do
          {:ok, status, site} ->
            %{
              domain: site.domain,
              timezone: site.timezone,
              status: Atom.to_string(status)
            }

          {:error, reason} ->
            %{
              domain: domain,
              status: "error",
              error: format_error(reason)
            }
        end
      end)

    has_created? = Enum.any?(results, &(&1.status == "created"))

    conn
    |> put_status(if(has_created?, do: 201, else: 200))
    |> json(%{sites: results})
  end

  def create(conn, %{"domain" => domain} = params) do
    case WynterProvisioning.ensure_site(domain, timezone: params["timezone"]) do
      {:ok, :created, site} ->
        conn
        |> put_status(201)
        |> json(%{status: "created", site: %{domain: site.domain, timezone: site.timezone}})

      {:ok, :existing, site} ->
        conn
        |> put_status(200)
        |> json(%{status: "existing", site: %{domain: site.domain, timezone: site.timezone}})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{error: format_error(reason)})
    end
  end

  def create(conn, _params) do
    conn
    |> put_status(400)
    |> json(%{error: "Provide `domain` or `domains`"})
  end

  defp require_provision_token(conn, _opts) do
    expected = WynterProvisioning.config()[:token]

    cond do
      not is_binary(expected) or String.trim(expected) == "" ->
        conn
        |> put_status(404)
        |> json(%{error: "Provisioning API not configured"})
        |> halt()

      authorized?(conn, expected) ->
        conn

      true ->
        conn
        |> put_status(401)
        |> json(%{error: "Unauthorized"})
        |> halt()
    end
  end

  defp authorized?(conn, expected) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> provided] ->
        provided = String.trim(provided)
        byte_size(provided) == byte_size(expected) and Plug.Crypto.secure_compare(provided, expected)

      _ ->
        false
    end
  end

  defp format_error(%Ecto.Changeset{} = changeset) do
    Plausible.ChangesetHelpers.traverse_errors(changeset)
  end

  defp format_error(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp format_error(reason), do: inspect(reason)
end
