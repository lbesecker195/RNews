defmodule RNewsWeb.CategoryLive.Form do
  @moduledoc "Create or edit a category: its keywords, search window and schedule."
  use RNewsWeb, :live_view

  alias RNews.{Billing, Sites}
  alias RNews.Sites.Category

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        {@page_title}
        <:subtitle>{@site.name}</:subtitle>
      </.header>

      <.form for={@form} id="category-form" phx-change="validate" phx-submit="save" class="space-y-2">
        <.input
          field={@form[:name]}
          type="text"
          label="Name (shown in the menu)"
          placeholder="Electric Vehicles"
        />
        <.input
          field={@form[:keywords_text]}
          type="textarea"
          rows="2"
          label="Keywords, separated by commas"
          placeholder="electric vehicles, EV charging, Tesla"
        />
        <p class="-mt-1 mb-3 text-sm text-base-content/70">
          RNews searches Google News for any of these. Multi-word keywords are matched as phrases.
        </p>

        <.input
          field={@form[:description]}
          type="textarea"
          rows="2"
          label="What this section covers (optional)"
          placeholder="Vision, M&A, market shifts, and board-level strategy."
        />
        <p class="-mt-1 mb-3 text-sm text-base-content/70">
          Before writing, Claude checks that the article fits this. Without it, the name and keywords are used.
        </p>

        <div class="grid gap-4 sm:grid-cols-2">
          <.input
            field={@form[:lookback_hours]}
            type="select"
            label="Look at news from the last"
            options={Enum.map(Category.lookback_options(), &{hours_label(&1), &1})}
          />
          <.input
            field={@form[:interval_hours]}
            type="select"
            label="Write a new article every"
            options={Enum.map(Category.interval_options(), &{hours_label(&1), &1})}
          />
          <.input
            field={@form[:article_words]}
            type="select"
            label="Article length"
            options={Enum.map(@article_words, &{words_label(&1), &1})}
          />
        </div>
        <p class="-mt-1 mb-3 text-sm text-base-content/70">
          <%= if length(@article_words) == 1 do %>
            Need longer articles? Ask about <.link navigate={~p"/billing"} class="underline">Enterprise</.link>.
          <% else %>
            The more facts a story has, the longer its article.
          <% end %>
        </p>

        <.input field={@form[:slug]} type="text" label="URL slug" />
        <.input field={@form[:enabled]} type="checkbox" label="Publish on schedule" />

        <footer class="flex flex-wrap items-center gap-2 pt-2">
          <.button phx-disable-with="Saving..." variant="primary">Save category</.button>
          <.button navigate={~p"/sites/#{@site}"}>Cancel</.button>
          <button
            :if={@live_action == :edit}
            type="button"
            phx-click="delete"
            data-confirm="Delete this category and every article in it?"
            class="btn btn-ghost ml-auto text-error"
          >
            Delete category
          </button>
        </footer>
      </.form>
    </Layouts.app>
    """
  end

  defp words_label(most) do
    case Enum.min(Category.article_words_options()) do
      ^most -> "About #{most} words"
      least -> "#{least} to #{most} words"
    end
  end

  @impl true
  def mount(%{"site_id" => site_id} = params, _session, socket) do
    site = Sites.get_site!(socket.assigns.current_scope, site_id)
    most = Billing.limits(Billing.owner(%Category{site_id: site.id})).article_words

    {:ok,
     socket
     |> assign(:site, site)
     |> assign(:article_words, Enum.filter(Category.article_words_options(), &(&1 <= most)))
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    category = %Category{site_id: socket.assigns.site.id}

    socket
    |> assign(:page_title, "New category")
    |> assign(:category, category)
    |> assign(:form, to_form(Sites.change_category(category)))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    category = Sites.get_category!(socket.assigns.site, id)

    socket
    |> assign(:page_title, "Edit #{category.name}")
    |> assign(:category, category)
    |> assign(:form, to_form(Sites.change_category(category)))
  end

  @impl true
  def handle_event("validate", %{"category" => params}, socket) do
    changeset = Sites.change_category(socket.assigns.category, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"category" => params}, socket) do
    result =
      case socket.assigns.live_action do
        :new -> Sites.create_category(socket.assigns.site, params)
        :edit -> Sites.update_category(socket.assigns.category, params)
      end

    case result do
      {:ok, category} ->
        message =
          if socket.assigns.live_action == :new,
            do: "#{category.name} added. Its first article is written within a few minutes.",
            else: "#{category.name} saved."

        {:noreply,
         socket
         |> put_flash(:info, message)
         |> push_navigate(to: ~p"/sites/#{socket.assigns.site}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def handle_event("delete", _params, socket) do
    {:ok, category} = Sites.delete_category(socket.assigns.category)

    {:noreply,
     socket
     |> put_flash(:info, "#{category.name} deleted.")
     |> push_navigate(to: ~p"/sites/#{socket.assigns.site}")}
  end

  defp hours_label(hours) when rem(hours, 24) == 0 do
    case div(hours, 24) do
      1 -> "24 hours"
      7 -> "7 days"
      days -> "#{days} days"
    end
  end

  defp hours_label(1), do: "1 hour"
  defp hours_label(hours), do: "#{hours} hours"
end
