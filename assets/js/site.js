// Google Analytics on customers' news sites. Loaded only by sites with a GA4
// measurement ID, which is in the script tag's `data-ga4`.
//
// Besides page views it sends:
//
//   dwell_time    `seconds` the page was on screen. Time in a background tab
//                 does not count. Sent each time the page is left or hidden,
//                 with only the seconds since the last one, so add them up.
//                 Every page view sends one, with 0 for a reader who left
//                 within half a second.
//   scroll_depth  `percent_scrolled`: 10, 20 ... 100, each once per page.
//
// SeriouslySimpleAnalytics measures both by itself.

const ga4 = document.currentScript.dataset.ga4

window.dataLayer = window.dataLayer || []
function gtag() { window.dataLayer.push(arguments) }
window.gtag = gtag

// No cookies without consent where the law asks for it. Nothing asks for
// consent yet, so there Google only gets visits without identifiers.
gtag("consent", "default", {
  ad_storage: "denied",
  ad_user_data: "denied",
  ad_personalization: "denied",
  analytics_storage: "denied",
  region: [
    "AT", "BE", "BG", "CH", "CY", "CZ", "DE", "DK", "EE", "ES", "FI", "FR",
    "GB", "GR", "HR", "HU", "IE", "IS", "IT", "LI", "LT", "LU", "LV", "MT",
    "NL", "NO", "PL", "PT", "RO", "SE", "SI", "SK",
  ],
})
gtag("js", new Date())
gtag("config", ga4)

// Dwell time

const onScreen = () => document.visibilityState === "visible"
let shownAt = onScreen() ? performance.now() : null
let unsent = 0
let sent = false

function shown() {
  if (shownAt === null && onScreen()) shownAt = performance.now()
}

function hidden() {
  if (shownAt !== null) unsent += performance.now() - shownAt
  shownAt = null

  const seconds = Math.round(unsent / 1000)
  if (seconds === 0 && sent) return
  unsent -= seconds * 1000
  sent = true
  gtag("event", "dwell_time", {seconds, transport_type: "beacon"})
}

document.addEventListener("visibilitychange", () => onScreen() ? shown() : hidden())
window.addEventListener("pageshow", shown)
window.addEventListener("pagehide", hidden)

// Scroll depth

let next = 10
let waiting = false

function percentScrolled() {
  const {scrollTop, scrollHeight, clientHeight} = document.documentElement
  const most = scrollHeight - clientHeight
  // Zoomed browsers can stop a fraction of a pixel short of the end.
  return scrollTop >= most - 1 ? 100 : (scrollTop / most) * 100
}

function scrolled() {
  waiting = false
  for (const percent = percentScrolled(); next <= percent; next += 10) {
    gtag("event", "scroll_depth", {percent_scrolled: next})
  }
}

window.addEventListener("scroll", () => {
  if (!waiting) requestAnimationFrame(scrolled)
  waiting = true
}, {passive: true})
