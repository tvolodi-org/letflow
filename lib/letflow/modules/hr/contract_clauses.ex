defmodule Letflow.Modules.Hr.ContractClauses do
  @moduledoc """
  The whole-sentence names of the labour contract (T-5358): a sentence that is sometimes absent
  is one name with the whole sentence, in Russian and Kazakh, so the Word file needs no
  condition. An empty sentence leaves its paragraph out and Word renumbers the clauses.

  The sentences are those of the shipped file, word for word; the one new sentence is the term of
  an open-ended contract (design "templates for all documents", the shipped labour contract
  file). The names are offered in the field list, so a company can use them in its own template.
  """

  alias Letflow.Documents.FormPrint.Pdf

  @sentences %{
    "kk" => %{
      "probation_clause" =>
        "Қызметкер Шарт күшіне енген мезеттен бастап {probation} сынақ мерзімі белгіленіп жұмысқа қабылданады.",
      "probation_absence_clause" =>
        "Қызметкер нақты жұмыста болмаған кезең сынақ мерзіміне кірмейді.",
      "probation_failure_clause" =>
        "Сынақ мерзімі кезеңіндегі жұмыс нәтижесі теріс болған жағдайда, Жұмыс беруші, Шартты бұзуға негіз болған себептерді көрсете отырып, жазбаша түрде хабарлама беру арқылы онымен Шартты бұзуға құқылы.",
      "term_clause" =>
        "Осы Шарт {term_words} мерзімге жасалады және {start_date} бастап күшіне енеді.",
      "end_date_clause" =>
        "Қызметкердің еңбек міндеттерін аяқтау мерзімі (шарттың біту мерзімі) – {end_date} болып табылады.",
      "extension_clause" =>
        "Шарт мерзімі біткен жағдайда, оны Тараптардың өзара келісімі бойынша белгісіз мерзімге немесе бір жылдан кем емес уақытқа созуға болады. Шарт мерзімін ұзарту саны екі реттен артық болмау керек. Еңбек қатынастарын ұзарту барысында Шартты екі реттен артық созған жағдайда, онда ол сондай-ақ белгісіз мерзімге бекітілді деп саналады.",
      "renewal_1_clause" =>
        "Шарт әрекетінің мерзімі біткен жағдайда, егер Тараптардың ешқайсысы соңғы жұмыс күні барысында еңбек қатынастарын тоқтату туралы мәлімдемесе, онда ол бұрын белгіленген мерзімге ұзартылды, деп есептеледі, яғни {renewal_start_date} бастап {renewal_end_date} дейін ұзартылды деп есептеледі.",
      "renewal_2_clause" =>
        "Шарт әрекетінің {renewal_start_date} бастап {renewal_end_date} дейін мерзімі біткен жағдайда, егер Тараптардың ешқайсысы соңғы жұмыс күні барысында еңбек қатынастарын тоқтату туралы мәлімдемесе, онда ол бұрын белгіленген мерзімге ұзартылды, деп есептеледі, яғни {renewal2_start_date} бастап {renewal2_end_date} дейін ұзартылды деп есептеледі.",
      "renewal_3_clause" =>
        "Шарт мерзімі {renewal2_start_date} бастап {renewal2_end_date} дейін біткен жағдайда, егер Тараптардың ешқайсысы соңғы жұмыс күні барысында еңбек қатынастарын тоқтату туралы мәлімдемесе,оны Тараптардың өзара келісімі бойынша белгісіз мерзімге ұзартылды деп есептеледі.",
      "term_clause_open_ended" =>
        "Осы Шарт белгісіз мерзімге жасалады және {start_date} бастап күшіне енеді."
    },
    "ru" => %{
      "probation_clause" =>
        "Работник принимается c испытательным сроком – {probation} с начала действия Договора.",
      "probation_absence_clause" =>
        "В испытательный срок не засчитывается период, когда Работник фактически отсутствует на работе.",
      "probation_failure_clause" =>
        "При отрицательном результате работы Работника в период испытательного срока Работодатель вправе расторгнуть с ним Договор, уведомив его в письменной форме, с указанием причин, послуживших основанием для расторжения Договора.",
      "term_clause" =>
        "Настоящий Договор заключается сроком на {term_words} и вступает в силу {start_date}.",
      "end_date_clause" =>
        "Датой окончания осуществления трудовых обязанностей Работника (истечение срока договора) является– {end_date}.",
      "extension_clause" =>
        "При истечении срока Договора он может быть продлен Сторонами на неопределенный или определенный срок не менее одного года. Количество продлений срока Договора не может быть более двух раз. При продлении трудовых отношений более двух раз\u00A0Договор также считается заключенным на неопределенный срок.",
      "renewal_1_clause" =>
        "В случае истечения срока действия Договора, если ни одна из Сторон в течение последнего рабочего дня письменно не уведомила о прекращении трудовых отношений, он считается продленным на тот же срок, на который был ранее заключен, то есть на срок с {renewal_start_date} по {renewal_end_date}.",
      "renewal_2_clause" =>
        "В случае истечения срока действия Договора {renewal_start_date} по {renewal_end_date}, если ни одна из Сторон в течение последнего рабочего дня письменно не уведомила о прекращении трудовых отношений, он считается продленным на тот же срок, на который был ранее заключен, то есть на срок с {renewal2_start_date} до {renewal2_end_date}.",
      "renewal_3_clause" =>
        "При истечении срока Договора с {renewal2_start_date} до {renewal2_end_date}, если ни одна из Сторон в течение последнего рабочего дня письменно не уведомила о прекращении трудовых отношений Договор считается продленным Сторонами на неопределенный срок.",
      "term_clause_open_ended" =>
        "Настоящий Договор заключается на неопределенный срок и вступает в силу {start_date}."
    }
  }

  @probation ~w(probation_clause probation_absence_clause probation_failure_clause)
  @fixed_term ~w(end_date_clause extension_clause renewal_1_clause renewal_2_clause
                 renewal_3_clause)
  @names @probation ++ ["term_clause"] ++ @fixed_term

  # The typed clause reference of the employer's rights: the agreement-notice clause moves up
  # when the end date, extension and renewal clauses of a fixed term are left out.
  @notice_fixed_term "6.6.1"
  @notice_open_ended "6.4.1"

  @doc "The sentence names and the clause reference name."
  @spec names() :: [String.t()]
  def names, do: @names ++ ["notice_clause_number"]

  @doc """
  The sentences of one contract in `lang` ("ru" or "kk"). `values` holds the facts the sentences
  name (`"probation"`, `"term_words"`, `"start_date"`, ...); a fact that is not set prints an
  empty line. `shape` says which clauses the contract has: `:fixed_term?` and `:probation?`.
  """
  @spec sentences(String.t(), map(), %{fixed_term?: boolean(), probation?: boolean()}) :: map()
  def sentences(lang, values, %{fixed_term?: fixed_term?, probation?: probation?}) do
    wording = Map.fetch!(@sentences, lang)

    Map.new(@names, fn
      "term_clause" ->
        key = if fixed_term?, do: "term_clause", else: "term_clause_open_ended"
        {"term_clause", fill(wording[key], values)}

      name ->
        shown? = if name in @probation, do: probation?, else: fixed_term?
        {name, if(shown?, do: fill(wording[name], values), else: "")}
    end)
    |> Map.put(
      "notice_clause_number",
      if(fixed_term?, do: @notice_fixed_term, else: @notice_open_ended)
    )
  end

  defp fill(text, values) do
    Regex.replace(~r/\{([a-z0-9_]+)\}/, text, fn _, name ->
      case values[name] do
        value when is_binary(value) and value != "" -> value
        _ -> Pdf.blank()
      end
    end)
  end
end
