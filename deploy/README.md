# `deploy`

Puts RNews on the server. The main README explains the one-time set-up.

- `build.sh`: On the server: builds a release, migrates, switches to it and
  restarts.
- `cert.sh`: Gets a custom domain's certificate once its DNS points at the
  server.
- `credit.sh`: Shows the Claude credit left and what it has to cover, or notes a
  new amount.
- `deploy.sh`: Copies this checkout to the server and builds it there. Run this
  one.

The server gets every README but the main one left out, so none is published or
installed.

## See it live

- [news hosting on your own domain](https://app.rnews1.com/): what is deployed: the dashboard
- [RNews1 world news](https://www.rnews1.com/): and the news sites
