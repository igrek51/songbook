from pathlib import Path

from fastapi.testclient import TestClient

from crude.module.endpoint.webview import _json_for_script
from crude.server.fastapi import create_fastapi_app


def test_pwa_app_serving_and_legacy_redirects(tmp_path: Path, monkeypatch):
    pwa_dir = tmp_path / 'pwa'
    pwa_dir.mkdir()
    (pwa_dir / 'index.html').write_text('<!doctype html><title>Songbook v2</title>')
    (pwa_dir / 'sw.js').write_text('self.addEventListener("fetch", () => {});')
    (pwa_dir / 'main.dart.wasm').write_bytes(b'\x00asm\x01\x00\x00\x00')
    (pwa_dir / 'manifest.json').write_text('{"name":"Songbook"}')
    fonts_dir = pwa_dir / 'assets' / 'fonts'
    fonts_dir.mkdir(parents=True)
    (pwa_dir / 'assets' / 'FontManifest.json').write_text('[]')
    (fonts_dir / 'MaterialIcons-Regular.otf').write_bytes(b'OTTO')

    monkeypatch.setenv('SONGBOOK_WEB_APP_DIR', str(pwa_dir))

    client = TestClient(create_fastapi_app())

    r_no_slash = client.get('/app', follow_redirects=False)
    assert r_no_slash.status_code == 302
    assert r_no_slash.headers['location'] == '/app/'

    r_index = client.get('/app/')
    assert r_index.status_code == 200
    assert 'Songbook v2' in r_index.text
    assert r_index.headers.get('cache-control') == 'no-cache, no-store, must-revalidate'
    assert r_index.headers.get('cdn-cache-control') == 'no-store'

    r_sw = client.get('/app/sw.js')
    assert r_sw.status_code == 200
    assert r_sw.headers.get('cache-control') == 'no-cache, no-store, must-revalidate'
    assert r_sw.headers.get('cdn-cache-control') == 'no-store'

    r_wasm = client.get('/app/main.dart.wasm')
    assert r_wasm.status_code == 200
    assert 'application/wasm' in r_wasm.headers.get('content-type', '')
    assert r_wasm.headers.get('cdn-cache-control') == 'no-store'

    r_font_manifest = client.get('/app/assets/FontManifest.json')
    assert r_font_manifest.status_code == 200
    assert r_font_manifest.headers.get('cdn-cache-control') == 'no-store'

    r_icon_font = client.get('/app/assets/fonts/MaterialIcons-Regular.otf')
    assert r_icon_font.status_code == 200
    assert 'font/otf' in r_icon_font.headers.get('content-type', '')
    assert r_icon_font.headers.get('cdn-cache-control') == 'no-store'

    # SPA fallback for deep-link subpaths inside /app/
    r_spa = client.get('/app/cast/809102')
    assert r_spa.status_code == 200
    assert 'Songbook v2' in r_spa.text

    # Legacy React /ui/* paths always redirect to the v2 Web PWA (no React bundle served)
    for ui_home in ('/ui', '/ui/'):
        r_ui = client.get(ui_home, follow_redirects=False)
        assert r_ui.status_code == 302
        assert r_ui.headers['location'] == '/app/'

    r_cast = client.get('/ui/cast/809102/spectate', follow_redirects=False)
    assert r_cast.status_code == 302
    assert r_cast.headers['location'] == '/app/#/cast/809102'

    r_cast_bad = client.get('/ui/cast/bad!room/spectate', follow_redirects=False)
    assert r_cast_bad.status_code == 302
    assert r_cast_bad.headers['location'] == '/app/#/cast'

    r_editor = client.get('/ui/editor/session/abc', follow_redirects=False)
    assert r_editor.status_code == 302
    assert r_editor.headers['location'] == '/app/#/custom-songs'

    r_editor_song = client.get('/ui/editor/session/abc/song/123', follow_redirects=False)
    assert r_editor_song.status_code == 302
    assert r_editor_song.headers['location'] == '/app/#/custom-songs'

    # Legacy static/react mount is gone, while /favicon.ico stays served from landing assets
    r_fav = client.get('/favicon.ico')
    assert r_fav.status_code == 200
    assert r_fav.headers.get('content-type') == 'image/png'
    assert client.get('/asset-manifest.json').status_code == 404
    assert client.get('/static/js/main.js').status_code == 404


def test_pwa_app_returns_503_when_bundle_missing(tmp_path: Path, monkeypatch):
    monkeypatch.setenv('SONGBOOK_WEB_APP_DIR', str(tmp_path / 'missing'))
    client = TestClient(create_fastapi_app())
    resp = client.get('/app/')
    assert resp.status_code == 503
    assert resp.json()['error'] == 'pwa_not_deployed'


def test_android_assetlinks_json(monkeypatch):
    monkeypatch.setenv(
        'ANDROID_APP_LINK_SHA256_CERT_FINGERPRINTS',
        'AA:BB:CC:DD, EE:FF:00:11',
    )
    client = TestClient(create_fastapi_app())
    resp = client.get('/.well-known/assetlinks.json')
    assert resp.status_code == 200
    data = resp.json()
    assert len(data) == 2
    packages = {entry['target']['package_name'] for entry in data}
    assert packages == {'igrek.songbook', 'dev.igrek.songbook'}
    assert 'AA:BB:CC:DD' in data[0]['target']['sha256_cert_fingerprints']
    assert 'EE:FF:00:11' in data[0]['target']['sha256_cert_fingerprints']
    assert any(
        fp.startswith('1B:CD:F9:CD:')
        for fp in data[0]['target']['sha256_cert_fingerprints']
    )


def test_privacy_policy_page():
    client = TestClient(create_fastapi_app())
    for path in ('/privacy', '/privacy/'):
        resp = client.get(path)
        assert resp.status_code == 200
        assert 'text/html' in resp.headers.get('content-type', '')
        assert 'Songbook Privacy Policy' in resp.text
        assert 'drive.file' in resp.text


def test_root_landing_page_and_assets():
    client = TestClient(create_fastapi_app())

    resp = client.get('/', follow_redirects=False)
    assert resp.status_code == 200
    assert 'text/html' in resp.headers.get('content-type', '')
    assert 'Songbook' in resp.text
    assert 'https://play.google.com/store/apps/details?id=igrek.songbook' in resp.text
    assert 'https://igrek51.github.io/songbook' in resp.text
    assert 'https://github.com/igrek51/songbook' in resp.text
    assert '/app/' in resp.text
    assert 'Add to Home Screen' in resp.text
    assert 'Android (Firefox)' in resp.text
    assert 'Add app to Home screen' in resp.text
    assert 'Android (Chrome)' in resp.text
    assert 'Install and create shortcut' in resp.text
    assert 'iOS &amp; iPadOS (Safari)' in resp.text
    assert 'Sync your songs between all of your devices' in resp.text
    assert 'Community-created song database' in resp.text

    for asset in ('catalog.png', 'preview.png', 'cast.png', 'diagrams.png', 'tuner.png', 'icon.png'):
        img_resp = client.get(f'/landing/img/{asset}')
        assert img_resp.status_code == 200
        assert img_resp.headers.get('content-type') == 'image/png'

    traversal = client.get('/landing/../privacy.html')
    assert traversal.status_code == 404


def test_web_oauth_callback_page():
    client = TestClient(create_fastapi_app())
    for path in ('/oauth/web', '/oauth/web/'):
        resp = client.get(f'{path}?code=abc123&state=xyz789')
        assert resp.status_code == 200
        assert 'text/html' in resp.headers.get('content-type', '')
        assert resp.headers.get('cache-control') == 'no-cache, no-store, must-revalidate'
        assert resp.headers.get('cdn-cache-control') == 'no-store'
        assert "window.location.replace('/app/'+(window.location.search||'')" in resp.text


def test_legacy_song_share_intent_targets_main_activity_and_escapes():
    client = TestClient(create_fastapi_app())
    resp = client.get('/song?d=abc%2B123')
    assert resp.status_code == 200
    assert 'component=igrek.songbook/dev.igrek.songbook.MainActivity;' in resp.text
    assert 'intent://songbook.igrek.dev/song?d=abc%2B123#Intent;' in resp.text
    assert 'SharedSongOpenActivity' not in resp.text
    assert 'S.browser_fallback_url=https%3A%2F%2Fsongbook.igrek.dev%2Fapp%2F%23%2Fsong%3Fd%3Dabc%252B123' in resp.text

    xss = client.get('/song?d=%22%3E%3Cscript%3Ealert(1)%3C/script%3E')
    assert xss.status_code == 200
    assert '<script>alert(1)</script>' not in xss.text


def test_android_oauth_fallback_page_and_xss_escaping():
    client = TestClient(create_fastapi_app())
    resp = client.get('/oauth/android?code=abc123&state=xyz789')
    assert resp.status_code == 200
    assert 'text/html' in resp.headers.get('content-type', '')
    assert resp.headers.get('cache-control') == 'no-cache, no-store, must-revalidate'
    assert 'songbook://oauth/android?code=abc123&amp;state=xyz789' in resp.text

    # Malicious query parameter must be escaped in HTML and JS contexts.
    xss = client.get('/oauth/android?state=%22%3E%3C/script%3E%3Cscript%3Ealert(1)%3C/script%3E&a=1')
    assert xss.status_code == 200
    assert '<script>alert(1)</script>' not in xss.text
    script_body = xss.text.split('<script>', 1)[1].split('</script>', 1)[0]
    assert '\\u0026' in script_body

    # Direct helper check covers unencoded characters (<, >, &, U+2028, U+2029)
    # that some HTTP servers/clients pass through verbatim in the query string.
    escaped = _json_for_script('"></script><script>alert(1)</script>&\u2028\u2029')
    assert '\\u003c/script\\u003e' in escaped
    assert '\\u003cscript\\u003e' in escaped
    assert '\\u0026' in escaped
    assert '\\u2028' in escaped
    assert '\\u2029' in escaped
    assert '<' not in escaped
    assert '>' not in escaped
    assert '&' not in escaped
    assert '\u2028' not in escaped
    assert '\u2029' not in escaped


def test_stateless_share_redirect_routes():
    client = TestClient(create_fastapi_app())

    r_s2 = client.get('/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345', follow_redirects=False)
    assert r_s2.status_code == 302
    assert r_s2.headers['location'] == '/app/#/s2/1AbCdEfGhIjKlMnOpQrStUvWxYz012345'

    r_bad = client.get('/s2/bad', follow_redirects=False)
    assert r_bad.status_code == 400

    for path in ('/s', '/s/'):
        r_s = client.get(path)
        assert r_s.status_code == 200
        assert 'text/html' in r_s.headers.get('content-type', '')
        assert '/app/#/s?d=' in r_s.text
        assert 'SB1:' in r_s.text
