#!/usr/bin/env node
// Loads news articles in headless Chrome with JavaScript on and prints their
// readable text as JSON. Google News links (news.google.com/rss/articles/...)
// redirect to the publisher in the browser, so they can be passed as they are.
// From EU addresses Google first shows a cookie consent page; the script
// declines it ("Reject all") and carries on to the publisher.
//
//   node extract.mjs [--min-words 150] [--timeout 30000] [--budget 90000] URL...
//
// The URLs are tried in order and the first one that yields an article of at
// least --min-words words wins. Pages that their publisher marks as for
// subscribers only are passed over, however much text they show. The last line of stdout is always one JSON
// object:
//
//   {"ok": true, "index": 0, "url": "...", "title": "...", "site_name": "...",
//    "byline": "...", "published_time": "...", "paragraphs": ["..."],
//    "word_count": 812, "errors": [{"url": "...", "error": "..."}]}
//
//   {"ok": false, "errors": [{"url": "...", "error": "..."}]}
//
// An error whose "url" is null is the script's own failure, not the page's:
// the same stories are worth another try later.

import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import puppeteer from "puppeteer";

const require = createRequire(import.meta.url);
const READABILITY = readFileSync(require.resolve("@mozilla/readability/Readability.js"), "utf8");

const { minWords, timeout, budget, urls } = parseArgs(process.argv.slice(2));
const errors = [];

// Nothing can be read until this is fixed, so the other URLs are not tried.
class ReaderError extends Error {}

// Hard stop, so a hung page can never leave the job (or Chrome) running.
setTimeout(() => finish({ ok: false, errors: [...errors, { url: null, error: "crawler budget exceeded" }] }, 1), budget).unref();

let browser;
try {
  browser = await puppeteer.launch({
    headless: true,
    // Chrome refuses to start its sandbox as root (typical in containers).
    // Chrome's sandbox needs root or unprivileged user namespaces, which
    // Ubuntu 24.04 blocks by default; CHROME_NO_SANDBOX=1 turns it off there.
    args: [
      // Google's consent page is declined by its button's English words.
      "--lang=en-US",
      ...(process.getuid?.() === 0 || process.env.CHROME_NO_SANDBOX === "1"
        ? ["--no-sandbox", "--disable-setuid-sandbox"]
        : []),
    ],
  });

  for (const [index, url] of urls.entries()) {
    try {
      const article = await read(browser, url);
      const wordCount = countWords(article.paragraphs);

      if (wordCount < minWords) {
        const host = new URL(article.url).hostname;
        throw new Error(`only ${wordCount} words of article text at ${host} (paywall or not an article)`);
      }

      await finish({ ok: true, index, ...article, word_count: wordCount, errors }, 0);
    } catch (error) {
      if (error instanceof ReaderError) throw error;
      errors.push({ url, error: String(error?.message || error).split("\n")[0] });
    }
  }

  await finish({ ok: false, errors }, 0);
} catch (error) {
  await finish({ ok: false, errors: [...errors, { url: null, error: String(error?.message || error) }] }, 1);
}

async function read(browser, url) {
  const page = await browser.newPage();

  try {
    // Some publishers use CSP or Trusted Types that would block injecting Readability.
    await page.setBypassCSP(true);
    await page.setRequestInterception(true);
    page.on("request", (request) => {
      if (["image", "media", "font"].includes(request.resourceType())) request.abort();
      else request.continue();
    });

    await page.goto(url, { waitUntil: "domcontentloaded", timeout });
    await leaveGoogle(page);
    // Let client-rendered articles fill in. Pages that never go quiet are read as they are.
    await page.waitForNetworkIdle({ idleTime: 750, timeout: 10_000 }).catch(() => {});

    const article = await evaluate(page);
    if (!article) throw new Error(`no readable article at ${new URL(page.url()).hostname}`);
    if (article.paywalled) throw new Error(`the page at ${new URL(page.url()).hostname} is behind a paywall`);

    return { url: article.canonical || page.url(), ...article, canonical: undefined };
  } finally {
    await page.close().catch(() => {});
  }
}

// Google News article links load a page whose script forwards to the publisher.
// From the EU, Google first sends the browser to its cookie consent page.
// Declining there sets a cookie for the whole browser and sends it on to the
// article link, so only the first link of a run sees the page.
async function leaveGoogle(page) {
  const deadline = Date.now() + timeout;

  while (isGoogle(page.url())) {
    if (Date.now() > deadline) {
      if (isConsent(page.url())) throw new ReaderError("Google kept showing its cookie consent page");
      throw new Error("Google News did not redirect to the publisher");
    }

    if (isConsent(page.url())) await declineConsent(page);
    await sleep(250);
  }
}

// Presses "Reject all" on the consent page, then gives Google up to ten seconds
// to move on. The page reloads itself while it opens, which can lose the click,
// and the button may not be there yet; the caller then tries again until its
// deadline.
async function declineConsent(page) {
  const pressed = await page
    .evaluate(() => {
      const button = [...document.querySelectorAll('button, [role="button"], input[type="submit"]')].find(
        (el) => el.offsetWidth > 0 && (el.innerText || el.value || "").trim().toLowerCase() === "reject all",
      );
      button?.click();
      return Boolean(button);
    })
    .catch(() => false);

  for (let i = 0; pressed && i < 40 && isConsent(page.url()); i++) await sleep(250);
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function isGoogle(url) {
  const host = new URL(url).hostname;
  return host === "news.google.com" || isConsent(url);
}

function isConsent(url) {
  return new URL(url).hostname.startsWith("consent.google.");
}

// The page may still be navigating (redirect chains), which destroys the
// execution context mid-call; retry a few times.
async function evaluate(page) {
  for (let attempt = 1; ; attempt++) {
    try {
      await page.evaluate(READABILITY);
      return await page.evaluate(extractInPage);
    } catch (error) {
      if (attempt >= 4 || !/context was destroyed|navigat/i.test(String(error?.message))) throw error;
      await sleep(1000);
    }
  }
}

// Runs inside the page, after Readability.js has been evaluated there.
function extractInPage() {
  /* global Readability */
  if (behindPaywall()) return { paywalled: true };

  const article = new Readability(document.cloneNode(true)).parse();
  if (!article || !article.content) return null;

  // DOMParser documents are inert: no scripts run and nothing loads.
  const content = new DOMParser().parseFromString(article.content, "text/html");
  const blocks = [...content.body.querySelectorAll("p, h2, h3, h4, li, blockquote, pre")]
    .filter((el) => !el.querySelector("p, li, blockquote"))
    .map((el) => el.textContent.replace(/\s+/g, " ").trim())
    .filter((text) => text.length > 0);

  const paragraphs = blocks.length > 0 ? blocks : [article.textContent.replace(/\s+/g, " ").trim()];
  const canonical = document.querySelector('link[rel="canonical"]')?.href;
  const sameSite = canonical && new URL(canonical).hostname === location.hostname;

  return {
    canonical: sameSite ? canonical : null,
    title: article.title || document.title,
    site_name: article.siteName || null,
    byline: article.byline || null,
    published_time: article.publishedTime || null,
    paragraphs,
  };

  // Publishers tell search engines which pages are for subscribers, or Google
  // would take the hidden text for cloaking: "isAccessibleForFree": false in
  // the page's schema.org data, or a content tier.
  function behindPaywall() {
    const tier = document.querySelector('meta[property="article:content_tier"], meta[name="article:content_tier"]');
    if (/^(locked|metered)$/i.test(tier?.content?.trim() || "")) return true;

    const item = document.querySelector('[itemprop="isAccessibleForFree"]');
    if (item && isFalse(item.getAttribute("content") ?? item.textContent)) return true;

    return [...document.querySelectorAll('script[type="application/ld+json"]')].some((script) => {
      try {
        return notFree(JSON.parse(script.textContent));
      } catch {
        return false;
      }
    });
  }

  // Looks at the page's own data only, not at what it says of related stories.
  function notFree(node) {
    if (Array.isArray(node)) return node.some(notFree);
    if (!node || typeof node !== "object") return false;
    if ("isAccessibleForFree" in node && isFalse(node.isAccessibleForFree)) return true;
    return ["@graph", "hasPart", "mainEntity", "mainEntityOfPage"].some((key) => notFree(node[key]));
  }

  function isFalse(value) {
    return /^(https?:\/\/schema\.org\/)?false$/i.test(String(value).trim());
  }
}

function countWords(paragraphs) {
  return paragraphs.join(" ").split(/\s+/).filter(Boolean).length;
}

async function finish(result, code) {
  if (browser) await browser.close().catch(() => {});
  process.stdout.write(JSON.stringify(result) + "\n");
  process.exit(code);
}

function parseArgs(args) {
  const options = { minWords: 150, timeout: 30_000, budget: 90_000, urls: [] };

  for (let i = 0; i < args.length; i++) {
    switch (args[i]) {
      case "--min-words":
        options.minWords = Number(args[++i]);
        break;
      case "--timeout":
        options.timeout = Number(args[++i]);
        break;
      case "--budget":
        options.budget = Number(args[++i]);
        break;
      default:
        options.urls.push(args[i]);
    }
  }

  if (options.urls.length === 0) {
    process.stdout.write(JSON.stringify({ ok: false, errors: [{ url: null, error: "no URLs given" }] }) + "\n");
    process.exit(2);
  }

  return options;
}
