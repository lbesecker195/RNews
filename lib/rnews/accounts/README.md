# `lib/rnews/accounts`

People who have an account, and how they sign in.

- `scope.ex`: Who is calling. Functions that read an account's data take it
  first.
- `user.ex`: An account, with its subscription and plan.
- `user_notifier.ex`: The log-in and confirmation emails.
- `user_token.ex`: Tokens for sessions and emailed links.

## See it live

- [create a news site account](https://app.rnews1.com/users/register): sign-up
- [newsroom log-in](https://app.rnews1.com/users/log-in): by emailed link or password
- [a site run from one account](https://www.rnews1.com/): our own
