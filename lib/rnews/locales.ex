defmodule RNews.Locales do
  @moduledoc """
  The languages a news site is published in.

  Articles are written in English (the source locale) and translated into
  every locale in `translations/0` that the site has switched on.
  """

  @source "en"
  @translations ~w(es fr de it pt la el cs hu tr ru uk he ar fa ur hi bn id vi ja ko zh)

  @native_names %{
    "en" => "English",
    "es" => "Español",
    "fr" => "Français",
    "de" => "Deutsch",
    "it" => "Italiano",
    "pt" => "Português",
    "la" => "Latina",
    "el" => "Ελληνικά",
    "cs" => "Čeština",
    "hu" => "Magyar",
    "tr" => "Türkçe",
    "ru" => "Русский",
    "uk" => "Українська",
    "he" => "עברית",
    "ar" => "العربية",
    "fa" => "فارسی",
    "ur" => "اردو",
    "hi" => "हिन्दी",
    "bn" => "বাংলা",
    "id" => "Bahasa Indonesia",
    "vi" => "Tiếng Việt",
    "ja" => "日本語",
    "ko" => "한국어",
    "zh" => "中文"
  }

  # Also the names Claude is given, so they say which variety to write.
  @english_names %{
    "en" => "English",
    "es" => "Spanish",
    "fr" => "French",
    "de" => "German",
    "it" => "Italian",
    "pt" => "Brazilian Portuguese",
    "la" => "Latin",
    "el" => "Greek",
    "cs" => "Czech",
    "hu" => "Hungarian",
    "tr" => "Turkish",
    "ru" => "Russian",
    "uk" => "Ukrainian",
    "he" => "Hebrew",
    "ar" => "Arabic",
    "fa" => "Persian",
    "ur" => "Urdu",
    "hi" => "Hindi",
    "bn" => "Bengali",
    "id" => "Indonesian",
    "vi" => "Vietnamese",
    "ja" => "Japanese",
    "ko" => "Korean",
    "zh" => "Simplified Chinese"
  }

  @html_lang %{"zh" => "zh-Hans"}

  @right_to_left ~w(ar fa he ur)

  # Google does not permit ad code on pages in a language AdSense does not
  # support: https://support.google.com/adsense/answer/9727
  @without_adsense ~w(fa la)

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

  @doc "The value for a `dir` attribute: the direction the language is written in."
  def dir(locale) when locale in @right_to_left, do: "rtl"
  def dir(_locale), do: "ltr"

  @doc "Whether pages in the language may load Google AdSense."
  def adsense?(locale), do: locale not in @without_adsense
end
