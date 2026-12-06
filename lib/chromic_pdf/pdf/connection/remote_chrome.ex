# SPDX-License-Identifier: Apache-2.0

defmodule ChromicPDF.Connection.RemoteChrome do
  @moduledoc false

  require Logger

  @derive {Inspect, only: []}
  @enforce_keys [:url]
  defstruct [:url, opts: [], legacy: false]

  def wrap(config) do
    case config[:remote_chrome] do
      %__MODULE__{} ->
        config

      %{url: url} = remote ->
        Keyword.put(config, :remote_chrome, %__MODULE__{
          url: url,
          opts: Map.get(remote, :opts, [])
        })

      nil ->
        config
    end
  end

  def normalize(config) do
    config = wrap(config)

    case Keyword.pop(config, :chrome_address) do
      {nil, config} ->
        config

      {{host, port} = address, config} when is_binary(host) and is_integer(port) ->
        Logger.warning(":chrome_address is deprecated; use :remote_chrome instead")

        Keyword.put_new(config, :remote_chrome, %__MODULE__{
          url: address,
          legacy: true
        })

      {_address, _config} ->
        raise ArgumentError,
              ":chrome_address expects a {host, port} tuple; use :remote_chrome for a URL"
    end
  end
end
