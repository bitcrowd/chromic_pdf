# SPDX-License-Identifier: Apache-2.0

defmodule ChromicPDF.Connection.InetTest do
  use ExUnit.Case, async: true
  alias ChromicPDF.Connection

  test "direct URLs preserve the WebSocket path and query without HTTP discovery" do
    {:ok, listener} =
      :gen_tcp.listen(0, [:binary, active: false, packet: :line, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listener)
    request_target = "/devtools/browser/test?token=a%2Bb&empty="
    caller = self()

    server =
      Task.async(fn ->
        {:ok, socket} = :gen_tcp.accept(listener, 2_000)
        {:ok, first_line} = :gen_tcp.recv(socket, 0, 2_000)
        send(caller, {:request, first_line})

        headers =
          Stream.repeatedly(fn ->
            {:ok, line} = :gen_tcp.recv(socket, 0, 2_000)
            line
          end)
          |> Enum.take_while(&(&1 != "\r\n"))

        send(caller, {:headers, headers})

        [_, key] = Enum.find_value(headers, &Regex.run(~r/^Sec-WebSocket-Key: (.+?)\r\n$/i, &1))

        accept =
          :sha |> :crypto.hash(key <> "258EAFA5-E914-47DA-95CA-C5AB0DC85B11") |> Base.encode64()

        :ok =
          :gen_tcp.send(socket, [
            "HTTP/1.1 101 Switching Protocols\r\n",
            "Upgrade: websocket\r\n",
            "Connection: Upgrade\r\n",
            "Sec-WebSocket-Accept: ",
            accept,
            "\r\n\r\n"
          ])

        receive do
          :finish -> :ok
        end
      end)

    assert {:ok, connection} =
             Connection.start_link(
               remote_chrome: %{
                 url: "ws://127.0.0.1:#{port}#{request_target}",
                 opts: [extra_headers: [{"X-Fixture", "forwarded"}]]
               }
             )

    assert_received {:request, "GET " <> request_line}
    assert request_line == request_target <> " HTTP/1.1\r\n"
    assert_received {:headers, headers}
    assert "X-Fixture: forwarded\r\n" in headers
    GenServer.stop(connection)
    send(server.pid, :finish)
    Task.await(server)
  end

  test "legacy address stays in the child specification" do
    address = {"localhost", 9222}
    child = ChromicPDF.child_spec(chrome_address: address)
    assert {ChromicPDF, :start_link, [[chrome_address: ^address]]} = child.start
  end
end
