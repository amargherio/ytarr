defmodule Ytarr.Accounts do
  use Ash.Domain, otp_app: :ytarr, extensions: [AshAdmin.Domain]

  admin do
    show? true
  end

  resources do
    resource Ytarr.Accounts.Token
    resource Ytarr.Accounts.User
  end
end
