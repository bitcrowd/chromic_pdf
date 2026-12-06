# SPDX-License-Identifier: Apache-2.0

defmodule ChromicPDF.ResetTarget do
  @moduledoc false

  import ChromicPDF.ProtocolMacros
  @blank_url "data:text/html,%3C!doctype%20html%3E"

  def blank_url, do: @blank_url

  steps do
    call(:reset_history, "Page.resetNavigationHistory", [], %{})
    await_response(:history_reset, [])

    if_option :set_cookie do
      call(:clear_cookies, "Network.clearBrowserCookies", [], %{})
      await_response(:cleared, [])
    end

    call(:blank, "Page.navigate", [], %{"url" => @blank_url})
    await_response(:blanked, ["frameId"])
    await_notification(:fsl_after_blank, "Page.frameStoppedLoading", ["frameId"], [])
  end
end
