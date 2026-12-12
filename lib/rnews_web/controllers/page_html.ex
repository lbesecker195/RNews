defmodule RNewsWeb.PageHTML do
  @moduledoc """
  The home page of the dashboard's host, which offers RNews.

  Everything it shows is real: the sample is a story of our own news site, with
  its translations and what RNews recorded while making it, and the pictures
  below it are that site's newest stories. Enterprise has no numbers here, see
  `RNewsWeb.BillingComponents.enterprise_pitch/1`.
  """
  use RNewsWeb, :html

  import RNewsWeb.BillingComponents,
    only: [plan_features: 1, enterprise_pitch: 1, enterprise_link: 1]

  alias RNews.Billing

  @news_site "https://www.rnews1.com"
  @story "/cosmic/volunteer-trackers-followed-artemis-ii-orion-beyond-the-moon-nasa-analysis-finds/2026-12-04"

  # `show` is a whole class name, so that Tailwind finds it.
  @editions [
    %{
      locale: "en",
      name: "English",
      dir: "ltr",
      show:
        "group-has-[#sample-en:checked]/sample:visible group-has-[#sample-en:checked]/sample:opacity-100",
      section: "Best space news 2026",
      title: "Volunteer Trackers Followed Artemis II Orion Beyond the Moon, NASA Analysis Finds",
      summary:
        "NASA's review of the Artemis II volunteer tracking campaign found outside organizations can successfully track crewed spacecraft beyond low Earth orbit."
    },
    %{
      locale: "es",
      name: "Español",
      dir: "ltr",
      show:
        "group-has-[#sample-es:checked]/sample:visible group-has-[#sample-es:checked]/sample:opacity-100",
      section: "Mejores noticias del espacio 2026",
      title:
        "Rastreadores voluntarios siguieron a la nave Orion de Artemis II más allá de la Luna, según un análisis de la NASA",
      summary:
        "La revisión de la NASA sobre la campaña de rastreo voluntario de Artemis II concluyó que organizaciones externas pueden rastrear con éxito naves tripuladas más allá de la órbita terrestre baja."
    },
    %{
      locale: "ja",
      name: "日本語",
      dir: "ltr",
      show:
        "group-has-[#sample-ja:checked]/sample:visible group-has-[#sample-ja:checked]/sample:opacity-100",
      section: "最高の宇宙ニュース 2026",
      title: "ボランティアの追跡者がアルテミス2号のオリオン宇宙船を月の彼方まで追跡、NASAの分析で判明",
      summary: "NASAがアルテミス2号のボランティア追跡キャンペーンを検証した結果、外部組織が低地球軌道を超えて有人宇宙船を追跡できることが分かった。"
    },
    %{
      locale: "ar",
      name: "العربية",
      dir: "rtl",
      show:
        "group-has-[#sample-ar:checked]/sample:visible group-has-[#sample-ar:checked]/sample:opacity-100",
      section: "أفضل أخبار الفضاء 2026",
      title: "متطوعون رصدوا مركبة أوريون التابعة لأرتميس 2 بعد القمر وفق تحليل لناسا",
      summary:
        "تفيد مراجعة ناسا لحملة التتبع التطوعية في مهمة أرتميس 2 بأن المنظمات الخارجية قادرة على تتبع المركبات الفضائية المأهولة بنجاح إلى ما بعد المدار الأرضي المنخفض."
    }
  ]

  embed_templates "page_html/*"

  @doc "One story of our news site as its page looks, in the language the reader picks."
  def sample_story(assigns) do
    assigns = assign(assigns, editions: @editions, site: @news_site, story: @story)

    ~H"""
    <div id="sample" class="group/sample">
      <fieldset class="mb-3 flex flex-wrap items-center gap-1">
        <legend class="sr-only">Read the sample story in</legend>
        <label
          :for={edition <- @editions}
          class="cursor-pointer rounded-full px-3.5 py-1.5 text-sm font-medium text-base-content/70 transition-colors hover:text-base-content has-[:checked]:bg-base-content has-[:checked]:text-base-100 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-offset-2 has-[:focus-visible]:outline-primary"
        >
          <input
            type="radio"
            name="sample-language"
            id={"sample-#{edition.locale}"}
            value={edition.locale}
            checked={edition.locale == "en"}
            class="sr-only"
          />
          <span lang={edition.locale}>{edition.name}</span>
        </label>
      </fieldset>

      <div class="overflow-hidden rounded-xl border border-zinc-300 bg-white text-zinc-900 shadow-2xl shadow-zinc-900/15 dark:border-zinc-700 dark:shadow-black/40">
        <div class="flex items-center gap-3 border-b border-zinc-200 bg-zinc-100 px-4 py-2.5">
          <span class="flex gap-1.5" aria-hidden="true">
            <span :for={_ <- 1..3} class="size-2.5 rounded-full bg-zinc-300"></span>
          </span>
          <span class="grid min-w-0 flex-1 text-xs text-zinc-600">
            <a
              :for={edition <- @editions}
              href={"#{@site}/#{edition.locale}#{@story}"}
              class={[
                "invisible col-start-1 row-start-1 truncate rounded bg-white px-3 py-1 opacity-0 hover:text-zinc-900 hover:underline",
                edition.show
              ]}
            >
              www.rnews1.com/{edition.locale}/cosmic/volunteer-trackers-followed-artemis-ii
            </a>
          </span>
        </div>

        <div class="px-5 pt-5 sm:px-8">
          <p class="text-center font-serif text-3xl font-black tracking-tight" aria-hidden="true">
            RNews1
          </p>
          <div class="mt-4 border-t-4 border-double border-zinc-900"></div>

          <div class="grid py-5">
            <div
              :for={edition <- @editions}
              lang={edition.locale}
              dir={edition.dir}
              class={[
                "invisible col-start-1 row-start-1 opacity-0 motion-safe:transition-opacity motion-safe:duration-300",
                edition.show
              ]}
            >
              <p class="text-xs font-semibold uppercase tracking-wide text-blue-700">
                {edition.section}
              </p>
              <p class="mt-2 text-balance font-serif text-2xl font-black leading-tight sm:text-[1.7rem]">
                {edition.title}
              </p>
              <p class="mt-3 text-sm leading-relaxed text-zinc-600">{edition.summary}</p>
            </div>
          </div>
        </div>
        <img
          src={~p"/images/heroes/cosmic-4-800.webp"}
          alt="The gold mirrors of a space telescope in front of a colorful nebula"
          width="800"
          height="450"
          class="h-36 w-full object-cover sm:h-44"
        />
      </div>
    </div>
    """
  end

  @doc "How the sample story was made, with what RNews recorded at each step."
  def story_steps(assigns) do
    assigns = assign(assigns, site: @news_site, story: @story)

    ~H"""
    <ol id="steps" class="border-t border-base-content/15">
      <.step number="1" title="You choose the topics">
        Each section of your site is a list of keywords. Say what it covers, how far back to look and how often to publish.
        <:record>
          <p class="text-xs text-base-content/60">Keywords of our space section</p>
          <ul class="mt-2 flex flex-wrap gap-1.5">
            <li
              :for={
                word <- [
                  "NASA",
                  "astronomy",
                  "space telescope",
                  "asteroid",
                  "exoplanet",
                  "rocket launch"
                ]
              }
              class="rounded-full border border-base-content/20 px-2.5 py-1 text-sm"
            >
              {word}
            </li>
          </ul>
        </:record>
      </.step>
      <.step number="2" title="It finds the story few others have">
        From the top stories on Google News, RNews takes the one the fewest outlets are covering, and checks that it really is on your topic.
        <:record>
          <p class="text-xs text-base-content/60">Outlets with this story: 1</p>
          <p class="mt-2 font-serif text-lg font-bold leading-snug">
            NASA Volunteers Tracked Artemis II, Could Help Future Missions
          </p>
        </:record>
      </.step>
      <.step number="3" title="It collects the facts, then writes">
        One step reads the original report and lists its facts. Another writes a new article from that list alone, and names the outlet that had the story first.
        <:record>
          <dl class="grid grid-cols-3 gap-4">
            <div
              :for={
                {value, label} <- [
                  {"20", "facts and quotes recorded"},
                  {"506", "words written"},
                  {"NASA", "named as the source"}
                ]
              }
              class="flex flex-col-reverse justify-end"
            >
              <dt class="mt-1 text-xs leading-snug text-base-content/60">{label}</dt>
              <dd class="font-serif text-2xl font-black sm:text-3xl">{value}</dd>
            </div>
          </dl>
        </:record>
      </.step>
      <.step number="4" title="It translates and publishes">
        The article goes up on your domain, then in each language you chose. Headlines, menus and dates are translated too.
        <:record>
          <p class="text-xs text-base-content/60">Read the finished story</p>
          <ul class="mt-2 flex flex-wrap gap-x-5 gap-y-1">
            <li :for={
              {locale, name} <- [
                {"en", "English"},
                {"es", "Español"},
                {"ja", "日本語"},
                {"ar", "العربية"}
              ]
            }>
              <a
                href={"#{@site}/#{locale}#{@story}"}
                lang={locale}
                class="font-medium underline decoration-primary decoration-2 underline-offset-4 hover:decoration-4"
              >
                {name}
              </a>
            </li>
          </ul>
        </:record>
      </.step>
    </ol>
    """
  end

  attr :number, :string, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :record, required: true

  defp step(assigns) do
    ~H"""
    <li class="grid gap-x-10 gap-y-5 border-b border-base-content/15 py-8 md:grid-cols-[3rem_1fr_1fr]">
      <span class="font-serif text-4xl font-black leading-none text-primary" aria-hidden="true">
        {@number}
      </span>
      <div>
        <h3 class="font-serif text-xl font-black">{@title}</h3>
        <p class="mt-2 max-w-prose text-base-content/70">{render_slot(@inner_block)}</p>
      </div>
      <div class="rounded-lg bg-base-200 p-5">{render_slot(@record)}</div>
    </li>
    """
  end

  attr :question, :string, required: true
  slot :inner_block, required: true

  def faq(assigns) do
    ~H"""
    <details class="group border-b border-base-content/15">
      <summary class="flex cursor-pointer list-none items-center justify-between gap-4 py-4 text-left font-semibold [&::-webkit-details-marker]:hidden">
        {@question}
        <.icon
          name="hero-plus"
          class="size-5 shrink-0 text-base-content/50 transition-transform group-open:rotate-45"
        />
      </summary>
      <p class="max-w-prose pb-5 text-base-content/70">{render_slot(@inner_block)}</p>
    </details>
    """
  end

  attr :current_scope, :map, required: true
  attr :class, :any, default: nil

  def start_button(assigns) do
    ~H"""
    <.link
      navigate={if(@current_scope, do: ~p"/dashboard", else: ~p"/users/register")}
      class={["btn btn-primary btn-lg transition hover:-translate-y-0.5", @class]}
    >
      {if(@current_scope, do: "Go to your dashboard", else: "Start your news site")}
    </.link>
    """
  end
end
