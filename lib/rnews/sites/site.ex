defmodule RNews.Sites.Site do
  @moduledoc """
  A customer's news site.

  Every site is reachable at `<slug>.<sites_domain>` and, once the customer
  points a CNAME at that subdomain and it is verified, at its own
  `custom_domain` (e.g. `news.example.com`).
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias RNews.Locales

  @reserved_slugs ~w(www app api admin mail smtp ftp cname dashboard static assets status blog help docs hindi)
  @max_header_links 8

  schema "sites" do
    field :name, :string
    field :slug, :string
    field :tagline, :string
    # The front page's title for search engines, by language. `{languages}` in
    # one is how many languages the site has.
    field :home_titles, :map, default: %{}
    # When sections that publish once a day, or less often, start writing, in
    # `time_zone`, such as "America/Los_Angeles". Without it they start a whole
    # interval after their last run ended, a little later each day.
    field :daily_start, :time
    field :time_zone, :string, default: "Etc/UTC"
    field :custom_domain, :string
    field :domain_verified_at, :utc_datetime
    field :accent_color, :string, default: "#b91c1c"
    field :logo_url, :string
    field :translation_locales, {:array, :string}, default: []
    field :adsense_client, :string
    field :ga4_id, :string
    field :ssa_id, :string
    # Pages changed before this were sent to search engines (RNews.IndexNow).
    field :indexnow_at, :utc_datetime
    field :header_links_text, :string, virtual: true

    embeds_many :header_links, Link, on_replace: :delete, primary_key: false do
      field :label, :string
      field :url, :string
    end

    belongs_to :user, RNews.Accounts.User
    has_many :categories, RNews.Sites.Category, preload_order: [asc: :position, asc: :id]

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(site, attrs, user_scope) do
    site
    |> cast(attrs, [
      :name,
      :slug,
      :tagline,
      :custom_domain,
      :accent_color,
      :logo_url,
      :translation_locales,
      :header_links_text,
      :adsense_client,
      :ga4_id,
      :ssa_id
    ])
    |> validate_required([:name])
    |> validate_length(:name, max: 80)
    |> validate_length(:tagline, max: 160)
    |> put_default_slug()
    |> update_change(:slug, &String.downcase(String.trim(&1)))
    |> validate_required([:slug])
    |> validate_format(:slug, ~r/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/,
      message: "use lowercase letters, numbers and dashes (it becomes your subdomain)"
    )
    |> validate_exclusion(:slug, @reserved_slugs, message: "is reserved")
    |> unique_constraint(:slug)
    |> normalize_domain()
    |> validate_domain()
    |> validate_format(:accent_color, ~r/^#[0-9a-fA-F]{6}$/,
      message: "must be a hex color like #b91c1c"
    )
    |> validate_http_url(:logo_url)
    |> validate_subset(:translation_locales, Locales.translations())
    |> cast_header_links()
    |> normalize_adsense_client()
    |> normalize_id(
      :ga4_id,
      ~r/\bG-[A-Z0-9]{6,15}\b/i,
      &String.upcase/1,
      "must be a measurement ID like G-ABC123DEF4"
    )
    |> normalize_id(
      :ssa_id,
      ~r/\bacct_[a-z0-9]{4,40}\b/i,
      &String.downcase/1,
      "must be an account ID like acct_abc123def4"
    )
    |> put_change(:user_id, user_scope.user.id)
  end

  @doc "The header links as editable text, one `Label | URL` per line."
  def header_links_text(%__MODULE__{header_links: links}) do
    Enum.map_join(links || [], "\n", &"#{&1.label} | #{&1.url}")
  end

  defp put_default_slug(changeset) do
    case {get_field(changeset, :slug), get_change(changeset, :name)} do
      {slug, name} when slug in [nil, ""] and is_binary(name) ->
        put_change(changeset, :slug, RNews.Slug.slugify(name, 40))

      _ ->
        changeset
    end
  end

  defp normalize_domain(changeset) do
    case fetch_change(changeset, :custom_domain) do
      {:ok, nil} ->
        put_change(changeset, :domain_verified_at, nil)

      {:ok, domain} ->
        domain =
          domain
          |> String.trim()
          |> String.downcase()
          |> String.replace(~r{^[a-z]+://}, "")
          |> String.replace(~r{[/?#].*$}, "")
          |> String.trim_trailing(".")

        changeset
        |> put_change(:custom_domain, if(domain == "", do: nil, else: domain))
        |> put_change(:domain_verified_at, nil)

      :error ->
        changeset
    end
  end

  defp validate_domain(changeset) do
    validate_change(changeset, :custom_domain, fn :custom_domain, domain ->
      sites_domain = RNews.Sites.sites_domain()

      cond do
        not Regex.match?(
          ~r/^(?=.{4,253}$)([a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/,
          domain
        ) ->
          [custom_domain: "must be a hostname like news.example.com"]

        domain == RNews.Sites.app_host() or String.ends_with?(domain, "." <> sites_domain) or
            domain == sites_domain ->
          [custom_domain: "must be a domain you own"]

        true ->
          []
      end
    end)
  end

  # Takes a bare `pub-…` or `ca-pub-…` ID or the whole snippet AdSense
  # gives you, and stores the `ca-pub-…` client ID its script expects.
  defp normalize_adsense_client(changeset) do
    case fetch_change(changeset, :adsense_client) do
      {:ok, value} when is_binary(value) ->
        case Regex.run(~r/\b(?:ca-)?pub-(\d{10,20})\b/, value) do
          [_, digits] ->
            put_change(changeset, :adsense_client, "ca-pub-" <> digits)

          nil ->
            add_error(
              changeset,
              :adsense_client,
              "must be an AdSense publisher ID like ca-pub-1234567890123456"
            )
        end

      _ ->
        changeset
    end
  end

  # Takes a bare ID or the whole snippet it comes in, and stores the ID.
  defp normalize_id(changeset, field, pattern, tidy, message) do
    case fetch_change(changeset, field) do
      {:ok, value} when is_binary(value) ->
        case Regex.run(pattern, value) do
          [id] -> put_change(changeset, field, tidy.(id))
          nil -> add_error(changeset, field, message)
        end

      _ ->
        changeset
    end
  end

  defp validate_http_url(changeset, field) do
    validate_change(changeset, field, fn ^field, url ->
      case URI.parse(url) do
        %URI{scheme: scheme, host: host} when scheme in ["http", "https"] and is_binary(host) ->
          []

        _ ->
          [{field, "must be an http(s) URL"}]
      end
    end)
  end

  defp cast_header_links(changeset) do
    case fetch_change(changeset, :header_links_text) do
      :error ->
        changeset

      {:ok, text} ->
        lines =
          (text || "")
          |> String.split(~r/\R/, trim: true)
          |> Enum.map(&String.trim/1)
          |> Enum.reject(&(&1 == ""))

        parsed = Enum.map(lines, &parse_link_line/1)

        cond do
          length(parsed) > @max_header_links ->
            add_error(
              changeset,
              :header_links_text,
              "can hold at most #{@max_header_links} links"
            )

          Enum.any?(parsed, &match?(:error, &1)) ->
            add_error(
              changeset,
              :header_links_text,
              "each line must be `Label | https://url` or `Label | /path`"
            )

          true ->
            links = Enum.map(parsed, fn {:ok, link} -> link end)
            put_embed(changeset, :header_links, links)
        end
    end
  end

  defp parse_link_line(line) do
    with [label, url] <- String.split(line, "|", parts: 2),
         label = String.trim(label),
         url = String.trim(url),
         true <- label != "" and String.length(label) <= 40,
         true <- valid_link_url?(url) do
      {:ok, %__MODULE__.Link{label: label, url: url}}
    else
      _ -> :error
    end
  end

  defp valid_link_url?("/" <> rest), do: not String.starts_with?(rest, "/")

  defp valid_link_url?(url) do
    match?(%URI{scheme: s, host: h} when s in ["http", "https"] and is_binary(h), URI.parse(url))
  end
end
