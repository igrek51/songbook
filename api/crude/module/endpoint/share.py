import html as html_lib
import json
import os
from urllib.parse import quote

from fastapi import FastAPI
from fastapi.responses import HTMLResponse, JSONResponse

from crude.module.metrics import metric_request_shared_song

DEFAULT_PROD_FINGERPRINT = (
    "1B:CD:F9:CD:11:B1:C4:E9:0F:5B:6B:86:99:BB:3E:FB:83:2B:E3:E8:E8:33:06:36:C2:1B:23:14:A7:0C:69:01"
)


def build_android_asset_links() -> list[dict]:
    extra_raw = os.environ.get("ANDROID_APP_LINK_SHA256_CERT_FINGERPRINTS", "")
    extra = [fp.strip() for fp in extra_raw.split(",") if fp.strip()]
    prod_fps = list(dict.fromkeys([DEFAULT_PROD_FINGERPRINT, *extra]))
    links = [
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": "igrek.songbook",
                "sha256_cert_fingerprints": prod_fps,
            },
        },
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": "dev.igrek.songbook",
                "sha256_cert_fingerprints": prod_fps,
            },
        },
    ]
    return links


def setup_share_endpoints(app: FastAPI):

    @app.get("/song", tags=['share'])
    def _get_shared_song(d: str) -> HTMLResponse:
        metric_request_shared_song.inc()
        encoded_d = quote(d, safe='')
        fallback_url = f"https://songbook.igrek.dev/app/#/song?d={encoded_d}"
        encoded_fallback = quote(fallback_url, safe='')
        intent_url = (
            f"intent://songbook.igrek.dev/song?d={encoded_d}"
            "#Intent;scheme=https;package=igrek.songbook;"
            "component=igrek.songbook/dev.igrek.songbook.MainActivity;"
            f"S.browser_fallback_url={encoded_fallback};end"
        )
        escaped_intent = html_lib.escape(intent_url, quote=True)
        escaped_fallback = html_lib.escape(fallback_url, quote=True)
        js_intent = json.dumps(intent_url)
        html_content = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Opening Songbook Share...</title>
<meta http-equiv="refresh" content="3;url={escaped_fallback}" />
<script type="text/javascript">
function load() {{
    window.location.href = {js_intent};
}}
</script>
</head>
<body onload="load()">
Opening shared song in the <a href="{escaped_intent}">Songbook app</a> (or <a href="{escaped_fallback}">continue in browser</a>).
<br/>
<a href="https://play.google.com/store/apps/details?id=igrek.songbook">Get Songbook on Google Play</a>
</body>
</html>"""
        return HTMLResponse(
            content=html_content,
            status_code=200,
            headers={
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'CDN-Cache-Control': 'no-store',
                'Cloudflare-CDN-Cache-Control': 'no-store',
            },
        )

    @app.get("/.well-known/assetlinks.json", tags=['share'])
    def _get_android_assetlinks() -> JSONResponse:
        return JSONResponse(
            content=build_android_asset_links(),
            headers={'Cache-Control': 'public, max-age=3600'},
        )
