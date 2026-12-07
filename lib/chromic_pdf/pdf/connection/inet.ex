# SPDX-License-Identifier: Apache-2.0

if Code.ensure_loaded?(WebSockex) do
  defmodule ChromicPDF.Connection.Inet do
    @moduledoc false

    use ChromicPDF.Connection
    alias ChromicPDF.Connection.ConnectionLostError

    defmodule Websocket do
      @moduledoc false

      use WebSockex

      @spec start_link(binary(), keyword()) :: GenServer.on_start()
      def start_link(websocket_debugger_url, opts) do
        WebSockex.start_link(websocket_debugger_url, __MODULE__, %{parent_pid: self()}, opts)
      end

      @impl WebSockex
      def handle_frame({:text, msg}, %{parent_pid: parent_pid} = state) do
        send(parent_pid, {:frame, msg})

        {:ok, state}
      end

      @spec send_frame(pid(), binary()) :: :ok
      def send_frame(pid, msg) do
        :ok = WebSockex.send_frame(pid, {:text, msg})
      end
    end

    @impl ChromicPDF.Connection
    def handle_init(opts) do
      {:ok, ws_pid} = connect(opts)
      {:ok, %{ws_pid: ws_pid}}
    end

    @impl ChromicPDF.Connection
    def handle_msg(msg, %{ws_pid: ws_pid}) do
      Websocket.send_frame(ws_pid, msg)
    end

    @impl GenServer
    def handle_info({:frame, msg}, state) do
      send_msg_to_channel(msg, state)

      {:noreply, state}
    end

    defp connect(opts) do
      case Keyword.fetch(opts, :remote_chrome) do
        {:ok, %{url: url} = remote} ->
          connect_remote(url, Map.get(remote, :opts, []))

        :error ->
          opts
          |> Keyword.fetch!(:chrome_address)
          |> websocket_debugger_url()
          |> Websocket.start_link(insecure: true)
      end
    end

    defp connect_remote({host, port}, opts) do
      {host, port}
      |> websocket_debugger_url()
      |> connect_remote(opts)
    end

    defp connect_remote(address, opts) when is_binary(address) do
      with %URI{scheme: scheme, host: host, userinfo: nil, fragment: nil} <-
             URI.parse(address),
           true <- scheme in ["ws", "wss"] and is_binary(host) and host != "",
           {:ok, pid} <- Websocket.start_link(address, connection_options(scheme, opts)) do
        {:ok, pid}
      else
        _ ->
          raise ConnectionLostError, "failed to connect using the configured Chrome WebSocket URL"
      end
    end

    defp connection_options(scheme, opts) do
      Keyword.merge(tls_options(scheme), opts, fn
        :ssl_options, default, custom -> Keyword.merge(default, custom)
        _key, _default, custom -> custom
      end)
    end

    defp tls_options("ws"), do: []

    # WebSockex 0.5.2+ uses secure TLS defaults; remove this compatibility code when
    # ChromicPDF requires that version or newer.
    defp tls_options("wss") do
      [
        ssl_options: [
          verify: :verify_peer,
          cacerts: :public_key.cacerts_get(),
          customize_hostname_check: [
            match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
          ]
        ]
      ]
    end

    defp websocket_debugger_url({host, port}) do
      # Ensure inets app is started. Ignore error if it was already.
      :inets.start()

      url = String.to_charlist("http://#{host}:#{port}/json/version")
      # Chrome requires the "host" header to be set to either an ip address or localhost,
      # otherwise it will not accept the connection
      headers = [{~c"accept", ~c"application/json"}, {~c"host", ~c"localhost"}]
      http_request_opts = [ssl: [verify: :verify_none]]

      case :httpc.request(:get, {url, headers}, http_request_opts, []) do
        {:ok, {_, _, body}} ->
          body
          |> Jason.decode!()
          |> Map.fetch!("webSocketDebuggerUrl")
          # replace the "localhost" we've provided using the "host" header with
          # the actual address of the chrome instance
          |> String.replace("localhost", "#{host}:#{port}")


        {:error, {:failed_connect, _}} ->
          raise ConnectionLostError, "failed to connect to #{url}"
      end
    end
  end
end
