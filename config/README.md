# `config`

Settings for each environment. Secrets are never here: production reads them
from its environment (see the main README).

- `config.exs`: Settings for every environment: queues, schedules, models and
  languages.
- `dev.exs`: Development: port 4031 and code reloading.
- `prod.exs`: Production settings fixed at build time.
- `runtime.exs`: Reads the environment variables when the app starts, secrets
  included.
- `test.exs`: Tests: Claude, Stripe, Google News and DNS are stubbed.

## See it live

- [plans and pricing](https://app.rnews1.com/#pricing): what the billing settings control
- [world news by AI](https://www.rnews1.com/): the site these settings run
