# `lib/rnews_web/controllers`

Pages and answers that are not LiveViews, on the dashboard host.

- `article_api.ex`: Parameter handling shared by both article API controllers.
- `article_json.ex`: The JSON shape of the article API, the same on every host.
- `error_html.ex`: The dashboard's error pages.
- `error_json.ex`: Errors of the JSON API.
- `page_controller.ex`: The home page that offers RNews, and the dashboard
  host's `robots.txt`.
- `page_html.ex`: Renders the templates in `page_html`.
- `stripe_webhook_controller.ex`: Receives Stripe's subscription events.
- `user_session_controller.ex`: Logs people in and out.

## See it live

- [AI news generator](https://app.rnews1.com/): the home page
- [a live example of RNews](https://www.rnews1.com/): the site it describes
