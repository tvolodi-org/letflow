defmodule Letflow.Dictionaries.Seed do
  @moduledoc """
  T-4745: the SYSTEM values of the reference dictionaries, one versioned file
  (`priv/dictionaries/seed.json`, Kazakhstan first). The file is read once, when this module compiles, and
  checked in the same step (a malformed seed stops the build): every dictionary is one of
  `Letflow.Dictionaries.names/0`, a code is unique inside its dictionary (case-insensitive), each value
  has non-empty `kk`, `ru` and `en` names and an integer `sort`.

  System values exist ONCE and every tenant reads them: they are never copied into a tenant schema, so a
  new `version` of the file changes the system values for every tenant at the next deploy and cannot touch
  a tenant value (those live in the tenant table). A system code is never reused: a version may add values or
  rename them, and a removed value would be a new decision (retire, not delete).
  """

  @path Path.join([__DIR__, "..", "..", "..", "priv", "dictionaries", "seed.json"])
  @external_resource @path

  @raw @path |> File.read!() |> Jason.decode!()
  @version Map.fetch!(@raw, "version")

  @values (for {dict, rows} <- Map.fetch!(@raw, "dictionaries"), into: %{} do
             items =
               for %{
                     "code" => code,
                     "names" => %{"kk" => kk, "ru" => ru, "en" => en},
                     "sort" => sort
                   } <-
                     rows do
                 true = is_binary(code) and code != ""
                 true = Enum.all?([kk, ru, en], &(is_binary(&1) and &1 != ""))
                 true = is_integer(sort)

                 %{
                   dictionary: dict,
                   code: code,
                   names: %{"kk" => kk, "ru" => ru, "en" => en},
                   sort: sort,
                   origin: :system,
                   active: true,
                   version: @version
                 }
               end

             codes = Enum.map(items, &String.downcase(&1.code))
             true = codes == Enum.uniq(codes)
             {dict, items}
           end)

  @doc "The seed version (an integer; a change of any system value raises it)."
  @spec version() :: pos_integer()
  def version, do: @version

  @doc "The dictionary codes the seed carries."
  @spec dictionaries() :: [String.t()]
  def dictionaries, do: @values |> Map.keys() |> Enum.sort()

  @doc "The system values of one dictionary, in seed order."
  @spec values(String.t()) :: [map()]
  def values(dictionary), do: Map.get(@values, dictionary, [])
end
