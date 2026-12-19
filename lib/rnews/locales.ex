defmodule RNews.Locales do
  @moduledoc """
  The languages a news site is published in.

  Articles are written in English (the source locale) and translated into
  every locale in `translations/0` that the site has switched on.
  """

  @source "en"
  @translations ~w(es fr de it pt la el cs hu tr ru uk he ar fa ur hi bn id vi ja ko zh
                   sw ha zu yo am ig tw af)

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
    "zh" => "中文",
    "sw" => "Kiswahili",
    "ha" => "Hausa",
    "zu" => "isiZulu",
    "yo" => "Yorùbá",
    "am" => "አማርኛ",
    "ig" => "Igbo",
    "tw" => "Twi",
    "af" => "Afrikaans"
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
    "zh" => "Simplified Chinese",
    "sw" => "Swahili",
    "ha" => "Hausa",
    "zu" => "Zulu",
    "yo" => "Yoruba",
    "am" => "Amharic",
    "ig" => "Igbo",
    "tw" => "Asante Twi",
    "af" => "Afrikaans"
  }

  @html_lang %{"zh" => "zh-Hans"}

  @right_to_left ~w(ar fa he ur)

  # Google does not permit ad code on pages in a language AdSense does not
  # support: https://support.google.com/adsense/answer/9727
  @without_adsense ~w(fa la sw ha zu yo am ig tw af)

  # Chrome cannot write dates in these languages, and would use the reader's own.
  @date_names %{
    "ha" => %{
      months:
        ~w(Janairu Faburairu Maris Afirilu Mayu Yuni Yuli Agusta Satumba Oktoba Nuwamba Disamba),
      weekdays: ~w(Lahadi Litinin Talata Laraba Alhamis Jummaʼa Asabar)
    },
    "zu" => %{
      months:
        ~w(Januwari Februwari Mashi Ephreli Meyi Juni Julayi Agasti Septhemba Okthoba Novemba Disemba),
      weekdays: ~w(ISonto UMsombuluko ULwesibili ULwesithathu ULwesine ULwesihlanu UMgqibelo)
    },
    "yo" => %{
      months: [
        "Oṣù Ṣẹ́rẹ́",
        "Oṣù Èrèlè",
        "Oṣù Ẹrẹ̀nà",
        "Oṣù Ìgbé",
        "Oṣù Ẹ̀bibi",
        "Oṣù Òkúdu",
        "Oṣù Agẹmọ",
        "Oṣù Ògún",
        "Oṣù Owewe",
        "Oṣù Ọ̀wàrà",
        "Oṣù Bélú",
        "Oṣù Ọ̀pẹ̀"
      ],
      weekdays: [
        "Ọjọ́ Àìkú",
        "Ọjọ́ Ajé",
        "Ọjọ́ Ìsẹ́gun",
        "Ọjọ́rú",
        "Ọjọ́bọ",
        "Ọjọ́ Ẹtì",
        "Ọjọ́ Àbámẹ́ta"
      ]
    },
    "ig" => %{
      months:
        ~w(Jenụwarị Febrụwarị Maachị Epreel Mee Juun Julaị Ọgọọst Septemba Ọktoba Novemba Disemba),
      weekdays: ~w(Sọndee Mọnde Tiuzdee Wenezdee Tọọzdee Fraịdee Satọdee)
    },
    "tw" => %{
      months:
        ~w(Ɔpɛpɔn Ɔgyefoɔ Ɔbɛnem Oforisuo Kɔtɔnimaa Ayɛwohomumɔ Kitawonsa Ɔsanaa Ɛbɔ Ahinime Obubuo Ɔpɛnimaa),
      weekdays: ~w(Kwasiada Dwoada Benada Wukuada Yawoada Fiada Memeneda)
    }
  }

  # For "December 2026". Vietnamese, Chinese, Japanese and Korean number the
  # months, and the other languages have theirs in `@date_names`.
  @months %{
    "en" =>
      ~w(January February March April May June July August September October November December),
    "es" =>
      ~w(enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre),
    "fr" =>
      ~w(janvier février mars avril mai juin juillet août septembre octobre novembre décembre),
    "de" =>
      ~w(Januar Februar März April Mai Juni Juli August September Oktober November Dezember),
    "it" =>
      ~w(gennaio febbraio marzo aprile maggio giugno luglio agosto settembre ottobre novembre dicembre),
    "pt" =>
      ~w(janeiro fevereiro março abril maio junho julho agosto setembro outubro novembro dezembro),
    "la" =>
      ~w(Ianuarius Februarius Martius Aprilis Maius Iunius Iulius Augustus September October November December),
    "el" =>
      ~w(Ιανουάριος Φεβρουάριος Μάρτιος Απρίλιος Μάιος Ιούνιος Ιούλιος Αύγουστος Σεπτέμβριος Οκτώβριος Νοέμβριος Δεκέμβριος),
    "cs" => ~w(leden únor březen duben květen červen červenec srpen září říjen listopad prosinec),
    "hu" =>
      ~w(január február március április május június július augusztus szeptember október november december),
    "tr" => ~w(Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık),
    "ru" => ~w(январь февраль март апрель май июнь июль август сентябрь октябрь ноябрь декабрь),
    "uk" =>
      ~w(січень лютий березень квітень травень червень липень серпень вересень жовтень листопад грудень),
    "he" => ~w(ינואר פברואר מרץ אפריל מאי יוני יולי אוגוסט ספטמבר אוקטובר נובמבר דצמבר),
    "ar" => ~w(يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر),
    "fa" => ~w(ژانویه فوریه مارس آوریل مه ژوئن ژوئیه اوت سپتامبر اکتبر نوامبر دسامبر),
    "ur" => ~w(جنوری فروری مارچ اپریل مئی جون جولائی اگست ستمبر اکتوبر نومبر دسمبر),
    "hi" => ~w(जनवरी फ़रवरी मार्च अप्रैल मई जून जुलाई अगस्त सितंबर अक्टूबर नवंबर दिसंबर),
    "bn" => ~w(জানুয়ারি ফেব্রুয়ারি মার্চ এপ্রিল মে জুন জুলাই আগস্ট সেপ্টেম্বর অক্টোবর নভেম্বর ডিসেম্বর),
    "id" =>
      ~w(Januari Februari Maret April Mei Juni Juli Agustus September Oktober November Desember),
    "sw" =>
      ~w(Januari Februari Machi Aprili Mei Juni Julai Agosti Septemba Oktoba Novemba Desemba),
    "am" => ~w(ጃንዩወሪ ፌብሩወሪ ማርች ኤፕሪል ሜይ ጁን ጁላይ ኦገስት ሴፕቴምበር ኦክቶበር ኖቬምበር ዲሴምበር),
    "af" =>
      ~w(Januarie Februarie Maart April Mei Junie Julie Augustus September Oktober November Desember)
  }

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

  @doc """
  The names of the months, and of the weekdays from Sunday, for a language that
  browsers may not know them in. For the others, nil.
  """
  def date_names(locale), do: Map.get(@date_names, locale)

  @doc "The month of a date with its year, such as \"December 2026\", in the language."
  def month_year(locale, %Date{year: year, month: month}) do
    case locale do
      l when l in ["ja", "zh"] -> "#{year}年#{month}月"
      "ko" -> "#{year}년 #{month}월"
      "vi" -> "tháng #{month} năm #{year}"
      "hu" -> "#{year}. #{month_name(locale, month)}"
      l when l in ["es", "pt"] -> "#{month_name(locale, month)} de #{year}"
      _ -> "#{month_name(locale, month)} #{year}"
    end
  end

  defp month_name(locale, month),
    do: Enum.at(@months[locale] || @date_names[locale].months, month - 1)

  @doc "Whether pages in the language may load Google AdSense."
  def adsense?(locale), do: locale not in @without_adsense
end
