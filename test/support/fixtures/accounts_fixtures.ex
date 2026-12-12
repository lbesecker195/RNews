defmodule RNews.AccountsFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `RNews.Accounts` context.
  """

  import Ecto.Query

  alias RNews.Accounts
  alias RNews.Accounts.Scope

  @doc "Gives a user (or a scope's user) a Stripe subscription in `status`."
  def subscribe_user(user_or_scope, status \\ "active")

  def subscribe_user(%Scope{user: user} = scope, status),
    do: %{scope | user: subscribe_user(user, status)}

  def subscribe_user(%RNews.Accounts.User{} = user, status) do
    user
    |> Ecto.Changeset.change(
      stripe_customer_id: "cus_#{user.id}",
      subscription_id: "sub_#{user.id}",
      subscription_status: status
    )
    |> RNews.Repo.update!()
  end

  @doc "Puts a user (or a scope's user) on the Enterprise plan."
  def enterprise_user(%Scope{user: user} = scope), do: %{scope | user: enterprise_user(user)}

  def enterprise_user(%RNews.Accounts.User{} = user),
    do: user |> Ecto.Changeset.change(plan: "enterprise") |> RNews.Repo.update!()

  def unique_user_email, do: "user#{System.unique_integer()}@example.com"
  def valid_user_password, do: "hello world!"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      email: unique_user_email()
    })
  end

  def unconfirmed_user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> valid_user_attributes()
      |> Accounts.register_user()

    user
  end

  def user_fixture(attrs \\ %{}) do
    user = unconfirmed_user_fixture(attrs)

    token =
      extract_user_token(fn url ->
        Accounts.deliver_login_instructions(user, url)
      end)

    {:ok, {user, _expired_tokens}} =
      Accounts.login_user_by_magic_link(token)

    user
  end

  def user_scope_fixture do
    user = user_fixture()
    user_scope_fixture(user)
  end

  def user_scope_fixture(user) do
    Scope.for_user(user)
  end

  def set_password(user) do
    {:ok, {user, _expired_tokens}} =
      Accounts.update_user_password(user, %{password: valid_user_password()})

    user
  end

  def extract_user_token(fun) do
    {:ok, captured_email} = fun.(&"[TOKEN]#{&1}[TOKEN]")
    [_, token | _] = String.split(captured_email.text_body, "[TOKEN]")
    token
  end

  def override_token_authenticated_at(token, authenticated_at) when is_binary(token) do
    RNews.Repo.update_all(
      from(t in Accounts.UserToken,
        where: t.token == ^token
      ),
      set: [authenticated_at: authenticated_at]
    )
  end

  def generate_user_magic_link_token(user) do
    {encoded_token, user_token} = Accounts.UserToken.build_email_token(user, "login")
    RNews.Repo.insert!(user_token)
    {encoded_token, user_token.token}
  end

  def offset_user_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    RNews.Repo.update_all(
      from(ut in Accounts.UserToken, where: ut.token == ^token),
      set: [inserted_at: dt, authenticated_at: dt]
    )
  end
end
