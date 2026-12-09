# SPDX-License-Identifier: Apache-2.0

defmodule ChromicPDF.PlugTest do
  use ChromicPDF.Case, async: false
  use Plug.Test
  import ChromicPDF.TestAPI
  alias ChromicPDF.TestServer

  @moduletag :disable_logger

  describe "request forwarding via ChromicPDF.Plug" do
    setup do
      start_supervised!(ChromicPDF)
      start_supervised!(TestServer.bandit(:http))

      %{port: TestServer.port(:http)}
    end

    def render(conn, assigns) do
      Plug.Conn.send_resp(conn, 200, inspect(assigns))
    end

    @tag :pdftotext
    test "incoming Chrome request can be forwarded to MFA", %{port: port} do
      source =
        {:plug,
         url: "http://localhost:#{port}/with_plug",
         forward: {__MODULE__, :render, [%{hello: "world"}]}}

      print_to_pdf(source, fn text ->
        assert String.contains?(text, ~s(%{hello: "world"}))
      end)
    end

    @tag :pdftotext
    test "incoming Chrome request can be forwarded to function", %{port: port} do
      source =
        {:plug,
         url: "http://localhost:#{port}/with_plug",
         forward: fn conn -> Plug.Conn.send_resp(conn, 200, "HELLO") end}

      print_to_pdf(source, fn text ->
        assert String.contains?(text, "HELLO")
      end)
    end

    test "requests without cookie give a HTTP 403", %{port: port} do
      conn = conn(:get, "http://localhost:#{port}/with_plug")

      assert_raise ChromicPDF.Plug.MissingCookieError, fn ->
        ChromicPDF.Plug.call(conn, [])
      end
    end

    test "requests with invalid cookie give a HTTP 403", %{port: port} do
      conn =
        conn(:get, "http://localhost:#{port}/with_plug")
        |> put_req_header("cookie", "chromic_pdf_cookie=foo")

      assert_raise ChromicPDF.Plug.InvalidCookieError, fn ->
        ChromicPDF.Plug.call(conn, [])
      end
    end

    defp conn_with_cookie(port, value) do
      conn(:get, "http://localhost:#{port}/with_plug")
      |> put_req_header("cookie", "chromic_pdf_cookie=#{value}")
    end

    defp assert_forbidden(port, value) do
      assert_raise ChromicPDF.Plug.InvalidCookieError, fn ->
        ChromicPDF.Plug.call(conn_with_cookie(port, value), [])
      end

      assert Plug.Exception.status(%ChromicPDF.Plug.InvalidCookieError{}) == 403
    end

    test "legacy unsigned v1 wrapper cookies are rejected before decoding", %{port: port} do
      # Old format: base64 of an unsigned external term wrapping the signed token.
      crafted =
        {:v1, "not-a-signature"}
        |> :erlang.term_to_binary()
        |> Base.url_encode64()

      assert_forbidden(port, crafted)

      # Arbitrary (potentially malicious) external terms are never decoded.
      crafted =
        {:v1, fn -> :boom end}
        |> :erlang.term_to_binary()
        |> Base.url_encode64()

      assert_forbidden(port, crafted)
    end

    test "v2 cookies with forged or foreign signatures are rejected", %{port: port} do
      token = :erlang.term_to_binary({self(), make_ref()})

      forged = Plug.Crypto.sign(:crypto.strong_rand_bytes(32), "salt", token)

      assert_forbidden(port, "v2." <> forged)
      assert_forbidden(port, "v2.garbage")
      assert_forbidden(port, "v2.")
      assert_forbidden(port, forged)
    end

    test "server-minted cookies are accepted", %{port: port} do
      %{name: "chromic_pdf_cookie", value: "v2." <> _ = value} =
        ChromicPDF.Plug.start_agent_and_get_cookie(
          forward: fn conn -> Plug.Conn.send_resp(conn, 200, "HELLO") end
        )

      conn = ChromicPDF.Plug.call(conn_with_cookie(port, value), [])

      assert conn.status == 200
      assert conn.resp_body == "HELLO"
    end
  end
end
