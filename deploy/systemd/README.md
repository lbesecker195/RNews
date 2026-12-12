# `deploy/systemd`

Services that keep the app running and set up customers' domains.
`deploy/build.sh` installs them.

- `rnews-cert@.service`: Runs `deploy/cert.sh` for one domain.
- `rnews-cert@.timer`: Runs it every 5 minutes until the domain is live.
- `rnews.service`: The app.

## See it live

- [always-on news website](https://www.rnews1.com/): kept running by `rnews.service`
- [hosted news platform](https://app.rnews1.com/): where customers add a domain
