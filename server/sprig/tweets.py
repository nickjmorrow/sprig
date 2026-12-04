"""Tweets and self-threads through X's keyless embed endpoint (the one embedded tweets use)."""

import html
import logging
import math
from urllib.parse import urlsplit

import httpx

from sprig.extract import Extracted
from sprig.timing import word_count
from sprig.x_articles import FXTWITTER_URL, body_html, body_text, cover_html, preview_html

log = logging.getLogger(__name__)

SYNDICATION_URL = "https://cdn.syndication.twimg.com/tweet-result"
MAX_THREAD = 25
MAX_SHARE_WORDS = 40  # a tweet this short around one link is just pointing at it
X_HOSTS = {"x.com", "twitter.com", "www.x.com", "www.twitter.com", "mobile.twitter.com", "t.co"}
TITLE_CHARS = 80
BASE36 = "0123456789abcdefghijklmnopqrstuvwxyz"


def syndication_token(tweet_id: str) -> str:
    """Port of react-tweet's ((id / 1e15) * Math.PI).toString(36).replace(/(0+|\\.)/g, '')."""
    return to_base36(int(tweet_id) / 1e15 * math.pi).replace(".", "").replace("0", "")


def to_base36(value: float) -> str:
    """Number.prototype.toString(36) for a positive float: V8's shortest digits that round-trip."""
    integer = math.floor(value)
    fraction = value - integer
    delta = max(0.5 * (math.nextafter(value, math.inf) - value), math.nextafter(0.0, 1.0))
    digits: list[int] = []
    if fraction >= delta:
        while True:
            fraction *= 36
            delta *= 36
            digit = int(fraction)
            digits.append(digit)
            fraction -= digit
            if (fraction > 0.5 or (fraction == 0.5 and digit & 1)) and fraction + delta > 1:
                while digits and digits[-1] + 1 == 36:
                    digits.pop()
                if digits:
                    digits[-1] += 1
                else:
                    integer += 1
                break
            if fraction < delta:
                break
    head = ""
    while True:
        integer, remainder = divmod(integer, 36)
        head = BASE36[remainder] + head
        if not integer:
            break
    return head + ("." + "".join(BASE36[d] for d in digits) if digits else "")


def fetch_tweet(tweet_id: str, http: httpx.Client) -> dict:
    response = http.get(
        SYNDICATION_URL,
        params={"id": tweet_id, "token": syndication_token(tweet_id), "lang": "en"},
        timeout=20,
    )
    response.raise_for_status()
    tweet = response.json()
    if tweet.get("__typename") not in (None, "Tweet") or "text" not in tweet:
        raise ValueError(f"tweet {tweet_id} is unavailable ({tweet.get('__typename')})")
    note = tweet.get("note_tweet")
    if isinstance(note, dict) and not note.get("text"):
        add_long_text(tweet, http)
    return tweet


def add_long_text(tweet: dict, http: httpx.Client) -> None:
    """The embed endpoint cuts a long post at 280 characters and gives only the id of the rest.
    FxTwitter has the whole text and its links; without it the post keeps its opening."""
    tweet_id = tweet["id_str"]
    try:
        response = http.get(FXTWITTER_URL.format(tweet_id=tweet_id), headers={"User-Agent": "sprig-reader"}, timeout=20)
        response.raise_for_status()
        raw = response.json()["tweet"]["raw_text"]
        links = [
            {"url": facet["original"], "expanded_url": facet["replacement"], "display_url": facet["display"]}
            for facet in raw.get("facets", [])
            if facet["type"] == "url"
        ]
        text = raw["text"]
    except Exception as error:
        log.warning("long text for tweet %s unavailable: %r", tweet_id, error)
        return
    tweet["note_tweet"]["text"] = text
    tweet["entities"] = {**(tweet.get("entities") or {}), "urls": links}


def fetch_thread(tweet_id: str, http: httpx.Client) -> list[dict]:
    """The shared tweet plus the same author's tweets above it, oldest first."""
    thread = [fetch_tweet(tweet_id, http)]
    while len(thread) < MAX_THREAD:
        top = thread[0]
        parent_id = top.get("in_reply_to_status_id_str")
        if not parent_id or top.get("in_reply_to_screen_name") != top["user"]["screen_name"]:
            break
        try:
            thread.insert(0, fetch_tweet(parent_id, http))
        except (httpx.HTTPError, ValueError):
            break
    return thread


def tweet_text(tweet: dict) -> str:
    note = tweet.get("note_tweet")
    if isinstance(note, dict) and note.get("text"):
        return note["text"]
    start, end = tweet.get("display_text_range") or (0, len(tweet["text"]))
    return tweet["text"][start:end]


def outside_link(tweet: dict) -> str | None:
    """The one page off X that a tweet links to, if it links to exactly one."""
    links = (tweet.get("entities") or {}).get("urls", [])
    outside = {link["expanded_url"] for link in links if urlsplit(link["expanded_url"]).netloc.lower() not in X_HOSTS}
    return outside.pop() if len(outside) == 1 else None


def shared_link(tweet: dict) -> str | None:
    """The page a tweet exists to share: its one outside link, when there's little else to it."""
    link = outside_link(tweet)
    if not link:
        return None
    text = tweet_text(tweet)
    for found in (tweet.get("entities") or {}).get("urls", []):
        text = text.replace(found["url"], "")
    return link if word_count(text) <= MAX_SHARE_WORDS else None


def tweet_text_html(tweet: dict) -> str:
    body = html.escape(tweet_text(tweet))
    entities = tweet.get("entities") or {}
    for link in entities.get("urls", []):
        anchor = f'<a href="{html.escape(link["expanded_url"])}">{html.escape(link["display_url"])}</a>'
        body = body.replace(link["url"], anchor)
    for media in entities.get("media", []):
        body = body.replace(media["url"], "")
    paragraphs = [line for line in body.strip().split("\n") if line.strip()]
    return "".join(f"<p>{line}</p>" for line in paragraphs)


def tweet_card(tweet: dict, footer: str = "", quoted: bool = False) -> str:
    user = tweet["user"]
    css_class = "tweet quoted" if quoted else "tweet"
    parts = [
        f'<article class="{css_class}">',
        f"<header><b>{html.escape(user['name'])}</b> <span>@{html.escape(user['screen_name'])}</span></header>",
        tweet_text_html(tweet),
    ]
    for media in tweet.get("mediaDetails") or []:
        parts.append(f'<img src="{html.escape(media["media_url_https"])}" alt="">')
    if quoted_tweet := tweet.get("quoted_tweet"):
        parts.append(tweet_card(quoted_tweet, quoted=True))
    if footer:
        parts.append(f"<footer>{footer}</footer>")
    parts.append("</article>")
    return "".join(parts)


def thread_to_extracted(thread: list[dict]) -> Extracted:
    first = thread[0]
    author = first["user"]
    total = len(thread)
    cards = [tweet_card(tweet, footer=f"{i}/{total}" if total > 1 else "") for i, tweet in enumerate(thread, 1)]
    text = "\n\n".join(tweet_text(tweet) for tweet in thread)
    first_line = " ".join(tweet_text(first).split())
    return Extracted(
        title=f"{author['name']}: {first_line[:TITLE_CHARS]}",
        author=author["name"],
        site=f"@{author['screen_name']}",
        published_at=first.get("created_at"),
        html="".join(cards),
        text=text,
    )


def embedded_tweet_cards(article: dict, http: httpx.Client) -> dict[str, str]:
    """Cards for the posts an article embeds; one that can't be fetched is left out (it stays a link)."""
    cards = {}
    for entry in article["content"].get("entityMap", []):
        if entry["value"]["type"] != "TWEET":
            continue
        tweet_id = entry["value"]["data"]["tweetId"]
        try:
            cards[tweet_id] = tweet_card(fetch_tweet(tweet_id, http), quoted=True)
        except (httpx.HTTPError, ValueError):
            continue
    return cards


def article_to_extracted(thread: list[dict], owner: dict, article: dict | None, tweet_cards: dict[str, str] | None = None) -> Extracted:
    """A tweet that carries an X Article. A lone tweet announcing its own article becomes the
    article; a thread or a quote keeps its cards and gets the article underneath."""
    summary = owner["article"]
    title = (article or summary).get("title") or "Article on X"
    body = cover_html(article or summary) + (body_html(article, tweet_cards) if article else preview_html(summary))
    text = body_text(article) if article else summary.get("preview_text", "")
    if len(thread) > 1 or owner is not thread[0]:
        cards = thread_to_extracted(thread)
        cards.html += f"<hr><h2>{html.escape(title)}</h2>{body}"
        cards.text += "\n\n" + text
        return cards
    return Extracted(
        title=title,
        author=owner["user"]["name"],
        site=f"@{owner['user']['screen_name']}",
        published_at=owner.get("created_at"),
        html=body,
        text=text,
        kind="article",  # so the reader gives it a headline, like any other article
    )
