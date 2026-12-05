# SPDX-License-Identifier: Apache-2.0

defmodule ChromicPDF.ResetTarget do
  @moduledoc false

  import ChromicPDF.ProtocolMacros
  import ChromicPDF.Utils, only: [priv_asset: 1]

  # A directly connected browser cannot read ChromicPDF's local assets.
  defp blank_url(%{chrome_address: address}) when is_function(address, 0),
    do: %{"url" => "data:text/html,%3C!doctype%20html%3E"}

  defp blank_url(_state), do: %{"url" => "file://#{priv_asset("blank.html")}"}

  steps do
    call(:reset_history, "Page.resetNavigationHistory", [], %{})
    await_response(:history_reset, [])

    if_option :set_cookie do
      call(:clear_cookies, "Network.clearBrowserCookies", [], %{})
      await_response(:cleared, [])
    end

    call(:blank, "Page.navigate", &blank_url/1, %{})
    await_response(:blanked, ["frameId"])
    await_notification(:fsl_after_blank, "Page.frameStoppedLoading", ["frameId"], [])
  end
end
