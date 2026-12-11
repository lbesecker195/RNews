defmodule RNews.Locales do
  @moduledoc """
  The languages a news site is published in.

  Articles are written in English (the source locale) and translated into
  every locale in `translations/0` that the site has switched on.
  """

  @source "en"
  @translations ~w(es fr de it ru ja zh)

  @native_names %{
    "en" => "English",
    "es" => "Español",
    "fr" => "Français",
    "de" => "Deutsch",
    "it" => "Italiano",
    "ru" => "Русский",
    "ja" => "日本語",
    "zh" => "中文"
  }

  @english_names %{
    "en" => "English",
    "es" => "Spanish",
    "fr" => "French",
    "de" => "German",
    "it" => "Italian",
    "ru" => "Russian",
    "ja" => "Japanese",
    "zh" => "Simplified Chinese"
  }

  @html_lang %{"zh" => "zh-Hans"}

  @doc "The locale articles are written in."
  def source, do: @source

  @doc "Every locale an article can be translated into."
  def translations, do: @translations

  @doc "The source locale followed by every translation locale."
  def all, do: [@source | @translations]

  def valid?(locale), do: locale in all()

  def native_name(locale), do: Map.fetch!(@native_names, locale)
  def english_name(locale), do: Map.fetch!(@english_names, locale)

  @doc "The value for an `<html lang>` or `hreflang` attribute."
  def html_lang(locale), do: Map.get(@html_lang, locale, locale)
end
