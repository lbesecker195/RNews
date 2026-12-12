defmodule RNewsWeb.Site.HindiHost do
  @moduledoc """
  Sends `hindi.<sites_domain>`, where an older Hindi news site was, to the
  Hindi edition of our own news site (slug `www`): to the category its address
  or search is about, or to the front page when that is not clear.

      /search/label/TV                        ->  /hi/category/entertainment
      /search?q=नोटबंदी                        ->  /hi/category/business
      /2017/08/smartphone-will-be-ban-in...   ->  /hi/category/technology
      /author/admin/                          ->  /hi

  Files and API calls are 404s, as on every site (`RNewsWeb.Site.MissingPage`).
  """
  import Plug.Conn

  alias RNews.Sites
  alias RNews.Sites.Category
  alias RNewsWeb.Site.{MissingPage, Paths}

  @locale "hi"

  # Words that say what an address is about, by the slug of the category.
  # "vod" and "zb" are in the addresses of a video site, which crawlers still
  # ask this host for.
  @words %{
    "ai" => ~w(chatgpt openai),
    "business" => ~w(budget bank banks banking economy economic market markets stock stocks
        finance financial tax gst rupee company companies industry investment sensex nifty
        demonetisation demonetization elecrama newswire बजट बैंक नोटबंदी जीएसटी शेयर बाजार
        अर्थव्यवस्था व्यापार बिजनेस कंपनी रुपया टैक्स निवेश उद्योग),
    "cosmic" => ~w(space isro nasa moon mars astronomy chandrayaan अंतरिक्ष इसरो चंद्रयान चांद),
    "crypto" => ~w(bitcoin cryptocurrency blockchain बिटकॉइन क्रिप्टोकरेंसी),
    "entertainment" => ~w(vod zb tv movie movies film films bollywood hollywood cinema actor
        actress song songs music celebrity fashion lifestyle bahubali बॉलीवुड फिल्म फिल्में
        सिनेमा अभिनेता अभिनेत्री गाना संगीत टीवी बाहुबली लाइफस्टाइल),
    "health" => ~w(medical medicine doctor hospital disease yoga fitness vaccine corona covid
        सेहत योग अस्पताल डॉक्टर बीमारी कोरोना),
    "international" => ~w(india indian world pakistan china nepal modi bjp election elections
        politics भारत देश दुनिया विश्व पाकिस्तान चीन मोदी चुनाव राजनीति सरकार राजस्थान भाजपा
        कांग्रेस),
    "science" => ~w(scientist scientists research climate वैज्ञानिक),
    "sports" => ~w(sport cricket football hockey ipl tennis kabaddi olympics क्रिकेट फुटबॉल
        हॉकी आईपीएल),
    "technology" => ~w(tech smartphone smartphones mobile phone internet software computer
        gadget gadgets google facebook whatsapp iphone android टेक तकनीक मोबाइल स्मार्टफोन फोन
        इंटरनेट),
    "usa" => ~w(america american trump ट्रंप)
  }

  @doc "Answers a request for the old address. Returns nil for any other host."
  def call(conn) do
    with true <- old_host?(conn.host),
         %{} = site <- Sites.site_for_slug("www"),
         true <- @locale in Sites.locales(site) do
      conn |> answer(site) |> halt()
    else
      _ -> nil
    end
  end

  defp old_host?(host) do
    host = host |> String.downcase() |> String.trim_trailing(".")
    host in ["hindi." <> Sites.sites_domain(), "www.hindi." <> Sites.sites_domain()]
  end

  defp answer(conn, site) do
    segments = Enum.map(conn.path_info, &decode/1)

    if MissingPage.page?(segments) do
      url = Sites.public_url(site) <> path(segments ++ searched(conn), site)

      conn
      |> put_status(:moved_permanently)
      |> Phoenix.Controller.redirect(external: url)
    else
      conn |> put_resp_content_type("text/plain") |> send_resp(404, "Not found")
    end
  end

  defp path(segments, site) do
    categories = Sites.list_public_categories(site)

    case MissingPage.category(segments, categories) || about(segments, categories) do
      nil -> Paths.home_path(@locale)
      category -> Paths.category_path(@locale, category.slug)
    end
  end

  # The category of the first word that says something about one.
  defp about(segments, categories) do
    by_word =
      for category <- categories,
          word <- [Category.localized_name(category, @locale) | @words[category.slug] || []],
          into: %{},
          do: {plain(word), category}

    segments
    |> Enum.flat_map(&Regex.scan(~r/[\p{L}\p{M}\p{N}]+/u, plain(&1)))
    |> Enum.find_value(fn [word] -> by_word[word] end)
  end

  # Lowercase, and without the dot below a letter that Hindi writers often
  # leave out: फ़िल्म is also written फिल्म.
  defp plain(text) do
    text |> String.normalize(:nfd) |> String.replace("़", "") |> String.downcase()
  end

  defp searched(conn) do
    case fetch_query_params(conn).query_params do
      %{"q" => words} when is_binary(words) -> [words]
      _ -> []
    end
  end

  # An address that is not valid is left as it came.
  defp decode(segment) do
    decoded = URI.decode(segment)
    if String.valid?(decoded), do: decoded, else: segment
  rescue
    ArgumentError -> segment
  end
end
