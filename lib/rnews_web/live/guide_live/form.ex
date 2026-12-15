defmodule RNewsWeb.GuideLive.Form do
  @moduledoc """
  Writes or edits a guide by hand: its topic, the keyword that names its
  address, its search phrases, title and summary, and its text in a WYSIWYG
  editor (`assets/js/guide_editor.js`). A Markdown file can fill it in
  (`RNews.News.GuideFile`). Saving pins the guide to its topic's page
  (`RNews.News.Tags.pin/2`); a changed text is translated again.
  """
  use RNewsWeb, :live_view

  alias RNews.{Locales, Sites}
  alias RNews.News.{GuideFile, Tags}
  alias RNewsWeb.GuideLive.Markdown
  alias RNewsWeb.Site.Paths

  @types %{
    name: :string,
    keyword: :string,
    phrases: :string,
    title: :string,
    summary: :string,
    body_json: :string
  }

  # Search engines show about this much of a summary.
  @summary_length 160

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <.header>
        {@page_title}
        <:subtitle>{@site.name}</:subtitle>
        <:actions>
          <a
            :if={@tag}
            id="view-page"
            href={Sites.public_url(@site) <> Paths.tag_path(Locales.source(), @tag.slug)}
            target="_blank"
            class="btn btn-soft"
          >
            <.icon name="hero-arrow-top-right-on-square" /> View page
          </a>
          <form id="import-form" phx-change="import" phx-submit="import" class="contents">
            <label
              for={@uploads.markdown.ref}
              class="btn btn-soft cursor-pointer"
              title="Fill this in from a Markdown file"
            >
              <.icon name="hero-arrow-up-tray" /> Import Markdown
              <.live_file_input upload={@uploads.markdown} class="sr-only" />
            </label>
          </form>
        </:actions>
      </.header>

      <p
        :for={error <- upload_errors(@uploads.markdown) ++ entry_errors(@uploads.markdown)}
        class="mb-4 text-sm text-error"
      >
        {upload_error(error)}
      </p>

      <.form
        for={@form}
        id="guide-form"
        phx-change="validate"
        phx-submit="save"
        class="grid gap-x-8 gap-y-2 lg:grid-cols-[minmax(0,1fr)_20rem]"
      >
        <div class="min-w-0 space-y-2 lg:order-1">
          <.input
            field={@form[:title]}
            type="text"
            label="Title"
            placeholder="Best Google Analytics Alternatives in 2026"
            class="input input-lg w-full font-serif font-semibold"
          />
          <.input
            field={@form[:summary]}
            type="textarea"
            rows="2"
            label="Summary"
            placeholder="Shown under the title, and by search engines."
          />
          <p class={[
            "-mt-2 mb-3 text-right text-xs tabular-nums",
            if(@summary_length > @max_summary, do: "text-warning", else: "text-base-content/50")
          ]}>
            {@summary_length} / {@max_summary}
          </p>

          <span class="label mb-1">Text</span>
          <.editor id="guide-editor" field={@form[:body_json]} html={@html} />
          <p
            :if={@body_error}
            id="body-error"
            class="mt-1.5 flex items-center gap-1 text-sm text-error"
          >
            <.icon name="hero-exclamation-circle" class="size-5" /> {@body_error}
          </p>
          <p class="text-xs text-base-content/50">
            Type <kbd class="kbd kbd-xs">##</kbd>
            and a space for a heading, <kbd class="kbd kbd-xs">-</kbd>
            for a list, <kbd class="kbd kbd-xs">**bold**</kbd>
            for bold text.
            Links go to http(s) addresses only.
          </p>
        </div>

        <aside class="space-y-2 lg:order-2">
          <div class="rounded-box border border-base-300 bg-base-200/40 p-4">
            <%= if @tag do %>
              <span class="label mb-1">Topic</span>
              <p class="mb-3 font-medium">{@tag.name}</p>
            <% else %>
              <.input
                field={@form[:name]}
                type="text"
                label="Topic"
                placeholder="Google Analytics Alternatives"
              />
              <p class="-mt-1 mb-3 text-xs text-base-content/60">
                If the site already has this topic, its page gets this guide.
              </p>
            <% end %>

            <.input
              field={@form[:keyword]}
              type="text"
              label="Keyword for the address"
              placeholder="best Google Analytics alternatives"
            />
            <p
              id="address-preview"
              class="-mt-1 mb-3 break-all text-xs text-base-content/60"
            >
              <%= cond do %>
                <% @address -> %>
                  {Sites.public_url(@site)}<span class="font-semibold text-base-content">{@address}</span>
                <% blank?(@form[:keyword].value) -> %>
                  The search the page should rank for.
                <% true -> %>
                  <span class="text-warning">Another page has this address.</span>
              <% end %>
            </p>

            <.input
              field={@form[:phrases]}
              type="textarea"
              rows="5"
              label="More search phrases (optional)"
              placeholder="GA4 alternative"
            />
            <p class="-mt-1 text-xs text-base-content/60">
              One per line. Articles link to the page with these words.
            </p>
          </div>

          <div class="rounded-box border border-base-300 p-4 text-xs text-base-content/70">
            <p :if={@site.translation_locales != []}>
              Saving puts it live in English. Claude then translates it into {Enum.map_join(
                @site.translation_locales,
                ", ",
                &Locales.english_name/1
              )},
              once there is credit for it.
            </p>
            <p :if={@site.translation_locales == []}>Saving puts it live.</p>
          </div>

          <footer class="flex flex-wrap items-center gap-2 pt-2">
            <.button
              id="save-guide"
              phx-disable-with="Saving..."
              variant="primary"
              class="btn btn-primary flex-1"
            >
              <.icon name="hero-check" /> {if @tag, do: "Save guide", else: "Publish guide"}
            </.button>
            <.button navigate={~p"/sites/#{@site}/guides"}>Cancel</.button>
          </footer>
          <button
            :if={@tag}
            id="remove-guide"
            type="button"
            phx-click="remove"
            data-confirm="Take this guide off its page, in every language? This cannot be undone."
            class="btn btn-ghost btn-sm w-full text-error"
          >
            <.icon name="hero-trash" class="size-4" /> Remove guide
          </button>
        </aside>
      </.form>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :field, Phoenix.HTML.FormField, required: true
  attr :html, :string, required: true

  # The WYSIWYG editor. The hook owns everything in it, and keeps the hidden
  # input set to the document as JSON.
  defp editor(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="GuideEditor"
      phx-update="ignore"
      data-html={@html}
      class="guide-editor rounded-box border border-base-300 bg-base-100 shadow-sm transition focus-within:border-primary/50 focus-within:shadow-md"
    >
      <div
        role="toolbar"
        aria-label="Formatting"
        class="sticky top-0 z-10 flex flex-wrap items-center gap-0.5 rounded-t-box border-b border-base-300 bg-base-100/95 px-2 py-1.5 backdrop-blur"
      >
        <.tool cmd="undo" icon="hero-arrow-uturn-left" label="Undo" />
        <.tool cmd="redo" icon="hero-arrow-uturn-right" label="Redo" />
        <.separator />
        <.tool cmd="paragraph" text="Text" label="Plain text" />
        <.tool cmd="heading" text="Heading" label="Heading" />
        <.separator />
        <.tool cmd="bold" text="B" label="Bold" class="font-bold" />
        <.tool cmd="italic" text="I" label="Italic" class="font-serif italic" />
        <.tool cmd="code" icon="hero-code-bracket" label="Code" />
        <.tool cmd="link" icon="hero-link" label="Link" />
        <.separator />
        <.tool cmd="bulletList" icon="hero-list-bullet" label="Bulleted list" />
        <.tool cmd="orderedList" icon="hero-numbered-list" label="Numbered list" />
        <.tool cmd="table" icon="hero-table-cells" label="Table" />
        <span data-table-tools hidden class="flex flex-wrap items-center gap-0.5">
          <.separator />
          <.tool cmd="addRowAfter" text="+ Row" label="Add a row below" />
          <.tool cmd="addColumnAfter" text="+ Column" label="Add a column to the right" />
          <.tool cmd="deleteRow" text="− Row" label="Delete this row" />
          <.tool cmd="deleteColumn" text="− Column" label="Delete this column" />
          <.tool cmd="deleteTable" icon="hero-trash" label="Delete the table" />
        </span>
        <span data-words class="ml-auto px-2 text-xs tabular-nums text-base-content/50"></span>
      </div>
      <div
        data-link-bar
        hidden
        class="flex items-center gap-2 border-b border-base-300 bg-base-200/60 px-3 py-2"
      >
        <.icon name="hero-link" class="size-4 shrink-0 text-base-content/50" />
        <%!-- Not type="url": an address without https:// would stop the form from saving. --%>
        <input
          type="text"
          inputmode="url"
          autocomplete="off"
          aria-label="Link address"
          placeholder="https://example.com/page"
          class="input input-sm min-w-0 flex-1"
        />
        <button type="button" data-link-apply class="btn btn-primary btn-sm">Apply</button>
        <button type="button" data-link-remove class="btn btn-ghost btn-sm">Remove link</button>
      </div>
      <div data-editor class="px-5 py-4 sm:px-10 sm:py-8"></div>
      <input type="hidden" name={@field.name} value="" />
    </div>
    """
  end

  attr :cmd, :string, required: true
  attr :label, :string, required: true
  attr :icon, :string, default: nil
  attr :text, :string, default: nil
  attr :class, :string, default: nil

  defp tool(assigns) do
    ~H"""
    <button
      type="button"
      data-cmd={@cmd}
      title={@label}
      aria-label={@label}
      class={[
        "inline-flex h-8 min-w-8 items-center justify-center rounded-md px-2 text-sm text-base-content/70 transition-colors",
        "hover:bg-base-200 hover:text-base-content disabled:pointer-events-none disabled:opacity-30",
        "data-[active]:bg-primary/10 data-[active]:text-primary",
        @class
      ]}
    >
      <.icon :if={@icon} name={@icon} class="size-4" />
      <span :if={@text}>{@text}</span>
    </button>
    """
  end

  defp separator(assigns) do
    ~H"""
    <span class="mx-1 h-5 w-px bg-base-300" aria-hidden="true"></span>
    """
  end

  @impl true
  def mount(%{"site_id" => site_id} = params, _session, socket) do
    site = Sites.get_site!(socket.assigns.current_scope, site_id)

    {:ok,
     socket
     |> assign(site: site, body_error: nil, max_summary: @summary_length)
     |> allow_upload(:markdown,
       accept: ~w(.md .markdown .txt),
       max_entries: 1,
       max_file_size: 2_000_000,
       auto_upload: true,
       progress: &handle_progress/3
     )
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    socket
    |> assign(page_title: "New guide", tag: nil, markdown: "")
    |> put_params(%{})
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    %{tag: tag, guide: guide, phrases: phrases} = Tags.get_pinned!(socket.assigns.site, id)
    keyword = tag.page_keyword || ""

    params = %{
      "keyword" => keyword,
      "phrases" =>
        phrases
        |> Enum.reject(&(String.downcase(&1) == String.downcase(keyword)))
        |> Enum.join("\n"),
      "title" => guide && guide.title,
      "summary" => guide && guide.summary
    }

    socket
    |> assign(page_title: "Edit guide", tag: tag, markdown: (guide && guide.body) || "")
    |> put_params(params)
  end

  defp put_params(socket, params, action \\ nil) do
    site = socket.assigns.site
    tag = socket.assigns.tag
    changeset = changeset(params, tag)

    socket
    |> assign(:params, params)
    |> assign(:form, to_form(changeset, as: :guide, action: action))
    |> assign(:html, Markdown.to_html(socket.assigns.markdown))
    |> assign(:summary_length, String.length(params["summary"] || ""))
    |> assign(:address, Tags.address(site.id, params["keyword"], (tag && tag.id) || 0))
  end

  defp changeset(params, tag) do
    required = if tag, do: [:keyword, :title, :summary], else: [:name, :keyword, :title, :summary]

    {%{}, @types}
    |> Ecto.Changeset.cast(params, Map.keys(@types))
    |> Ecto.Changeset.validate_required(required)
    |> Ecto.Changeset.validate_length(:name, max: 40)
    |> Ecto.Changeset.validate_length(:title, max: 200)
    |> Ecto.Changeset.validate_length(:summary, max: 400)
    |> validate_address(tag)
  end

  defp validate_address(changeset, tag) do
    keyword = Ecto.Changeset.get_field(changeset, :keyword)
    site_id = changeset.params["site_id"]

    if keyword && site_id && is_nil(Tags.address(site_id, keyword, (tag && tag.id) || 0)),
      do: Ecto.Changeset.add_error(changeset, :keyword, "another page has this address"),
      else: changeset
  end

  @impl true
  def handle_event("validate", %{"guide" => params}, socket) do
    params = with_site(params, socket)
    {:noreply, socket |> put_params(params, :validate)}
  end

  def handle_event("save", %{"guide" => params}, socket) do
    %{site: site, tag: tag} = socket.assigns
    params = with_site(params, socket)
    changeset = changeset(params, tag)

    body =
      case params["body_json"] do
        json when json in [nil, ""] -> socket.assigns.markdown
        json -> Markdown.from_editor(json)
      end

    with {:ok, fields} <- Ecto.Changeset.apply_action(changeset, :save),
         :ok <- if(String.trim(body) == "", do: {:error, :body}, else: :ok),
         guide = guide(fields, body, tag),
         {:ok, tag} <- Tags.pin(site, guide) do
      {:noreply,
       socket
       |> put_flash(:info, "#{guide.title} is live at /#{tag.slug}.")
       |> push_navigate(to: ~p"/sites/#{site}/guides")}
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> assign(:markdown, body)
         |> assign(:form, to_form(changeset, as: :guide))
         |> assign(:body_error, if(String.trim(body) == "", do: "Write the guide's text."))}

      {:error, :body} ->
        {:noreply,
         socket |> assign(:markdown, body) |> assign(:body_error, "Write the guide's text.")}

      {:error, message} when is_binary(message) ->
        {:noreply, socket |> assign(:markdown, body) |> put_flash(:error, message)}
    end
  end

  def handle_event("import", _params, socket), do: {:noreply, socket}

  def handle_event("remove", _params, socket) do
    {:ok, tag} = Tags.unpin(socket.assigns.tag)

    {:noreply,
     socket
     |> put_flash(:info, "The guide on #{tag.name} is removed.")
     |> push_navigate(to: ~p"/sites/#{socket.assigns.site}/guides")}
  end

  defp handle_progress(:markdown, %{done?: false}, socket), do: {:noreply, socket}

  defp handle_progress(:markdown, entry, socket) do
    text =
      consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, File.read!(path)} end)

    case String.valid?(text) && GuideFile.read(text) do
      %{body: body} = guide when body != "" ->
        {keyword, phrases} =
          case guide.keywords do
            [keyword | phrases] -> {keyword, Enum.join(phrases, "\n")}
            [] -> {nil, nil}
          end

        imported =
          %{
            "name" => if(socket.assigns.tag, do: nil, else: guide.name),
            "keyword" => keyword,
            "phrases" => phrases,
            "title" => guide.title,
            "summary" => guide.summary
          }
          |> Enum.reject(fn {_key, value} -> is_nil(value) end)
          |> Map.new()

        params = socket.assigns.params |> Map.merge(imported) |> with_site(socket)

        {:noreply,
         socket
         |> assign(:markdown, body)
         |> assign(:body_error, nil)
         |> put_params(params, :validate)
         |> push_event("guide-editor:set", %{html: Markdown.to_html(body)})
         |> put_flash(:info, "#{entry.client_name} is in the editor. Check it, then save.")}

      _ ->
        {:noreply, put_flash(socket, :error, "#{entry.client_name} has no Markdown text in it.")}
    end
  end

  defp guide(fields, body, tag) do
    phrases =
      (fields[:phrases] || "")
      |> String.split(~r/[\r\n]+/, trim: true)
      |> Enum.map(&String.trim/1)

    keywords =
      [fields.keyword | phrases]
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq_by(&String.downcase/1)
      |> Enum.take(50)

    %{
      name: (tag && tag.name) || String.trim(fields.name),
      keywords: keywords,
      title: String.trim(fields.title),
      summary: String.trim(fields.summary),
      body: body
    }
  end

  defp with_site(params, socket), do: Map.put(params, "site_id", socket.assigns.site.id)

  defp blank?(value), do: value in [nil, ""] or String.trim(value) == ""

  defp entry_errors(upload), do: Enum.flat_map(upload.entries, &upload_errors(upload, &1))

  defp upload_error(:too_large), do: "That file is too large: 2 MB at most."
  defp upload_error(:not_accepted), do: "Import a Markdown file (.md)."
  defp upload_error(:too_many_files), do: "Import one file at a time."
  defp upload_error(_), do: "The file could not be read."
end
