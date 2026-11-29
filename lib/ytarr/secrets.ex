defmodule Ytarr.Secrets do
  use AshAuthentication.Secret

  def secret_for(
        [:authentication, :tokens, :signing_secret],
        Ytarr.Accounts.User,
        _opts,
        _context
      ) do
    Application.fetch_env(:ytarr, :token_signing_secret)
  end
end
