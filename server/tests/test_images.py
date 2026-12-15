"""A story's picture: where it comes from, and the backfill for stories saved before pictures were kept."""

import httpx

from sprig.extract import extract_article, first_image
from sprig.pipeline import backfill_images, process_item

from conftest import fixture_text

URL = "https://blog.example.com/postgres-mvcc"


def page(head: str = "") -> str:
    """The fixture article, with extra tags in its head."""
    return fixture_text("article.html").replace("</head>", f"{head}</head>", 1)


def serve(body: str) -> httpx.Client:
    return httpx.Client(transport=httpx.MockTransport(lambda r: httpx.Response(200, text=body, headers={"content-type": "text/html"})))


def test_first_image_takes_the_first_real_picture_as_a_web_address():
    content = (
        '<img src="data:image/gif;base64,R0lGOD" alt="">'
        '<img src="/logo.svg" alt="">'
        '<img src="/pixel.gif" width="1" height="1" alt="">'
        '<p>words</p><img src="/media/lead.jpg" alt=""><img src="/media/second.jpg" alt="">'
    )
    assert first_image(content, URL) == "https://blog.example.com/media/lead.jpg"


def test_first_image_takes_a_video_poster_and_finds_nothing_in_plain_text():
    assert first_image('<video poster="https://pbs.example.com/frame.jpg" src="v.mp4"></video>', URL) == "https://pbs.example.com/frame.jpg"
    assert first_image("<p>No pictures here.</p>", URL) is None


def test_an_article_takes_its_own_preview_picture():
    result = extract_article(page(head='<meta property="og:image" content="/cards/mvcc.png">'), URL)
    assert result.image == "https://blog.example.com/cards/mvcc.png"


def test_a_saved_story_keeps_its_preview_or_else_its_first_picture(store):
    with_preview = store.create_item(URL, source_html=page(head='<meta property="og:image" content="https://cdn.example.com/card.png">'))
    assert process_item(store, with_preview["id"], http=serve(""), tagger=None)["image_url"] == "https://cdn.example.com/card.png"
    inline = store.create_item("https://blog.example.com/other", source_html=page())
    done = process_item(store, inline["id"], http=serve(""), tagger=None)
    assert done["image_url"] == "https://blog.example.com/img/mvcc.png"  # the article's own figure


def test_a_story_without_a_picture_has_none(store):
    item = store.create_item(URL, source_html=page().replace('<figure><img src="/img/mvcc.png" alt="Row versions"></figure>', ""))
    assert process_item(store, item["id"], http=serve(""), tagger=None)["image_url"] is None


def test_backfill_uses_what_is_stored_then_fetches_the_page(store):
    stored = store.create_item("https://a.example/stored")
    store.update_item(stored["id"], status="ready", content_html='<p>x</p><img src="https://a.example/in-text.jpg" alt="">')
    fetched = store.create_item(URL)
    store.update_item(fetched["id"], status="ready", content_html="<p>text only</p>")
    pending = store.create_item("https://a.example/pending")
    seen = []

    def handler(request):
        seen.append(str(request.url))
        return httpx.Response(
            200,
            text=page(head='<meta property="og:image" content="https://cdn.example.com/card.png">'),
            headers={"content-type": "text/html"},
        )

    assert backfill_images(store, httpx.Client(transport=httpx.MockTransport(handler))) == 2
    assert store.get_item(stored["id"])["image_url"] == "https://a.example/in-text.jpg"
    assert store.get_item(fetched["id"])["image_url"] == "https://cdn.example.com/card.png"
    assert store.get_item(pending["id"])["image_url"] is None
    assert seen == [URL]  # only the story with nothing stored was fetched


def test_an_old_database_gains_the_picture_column(tmp_path):
    import sqlite3

    from sprig.store import Store

    path = tmp_path / "old.sqlite"
    Store(path)
    db = sqlite3.connect(path)
    db.execute("ALTER TABLE items DROP COLUMN image_url")
    db.commit()
    db.close()
    assert Store(path).create_item("https://a.example/1")["image_url"] is None
