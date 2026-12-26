import html as html_lib
import json
import mimetypes
import os
import re
from pathlib import Path

from fastapi import FastAPI, Request
from starlette.responses import FileResponse, HTMLResponse, JSONResponse, RedirectResponse, Response

from crude.module.metrics import metric_request_webview_index
from crude.server.errors import ValidationError

DRIVE_SHARE_ID_RE = re.compile(r'^[A-Za-z0-9_-]{10,80}$')
CAST_SESSION_ID_RE = re.compile(r'^[A-Za-z0-9_-]{1,32}$')


def _json_for_script(value: object) -> str:
    return (
        json.dumps(value)
        .replace('<', '\\u003c')
        .replace('>', '\\u003e')
        .replace('&', '\\u0026')
        .replace('\u2028', '\\u2028')
        .replace('\u2029', '\\u2029')
    )

mimetypes.add_type('application/wasm', '.wasm')
mimetypes.add_type('font/otf', '.otf')
mimetypes.add_type('font/ttf', '.ttf')

NO_CACHE_FILES = {
    'index.html',
    'flutter_bootstrap.js',
    'flutter_service_worker.js',
    'sw.js',
    'flutter.js',
    'main.dart.js',
    'main.dart.wasm',
    'manifest.json',
    'version.json',
    'FontManifest.json',
    'AssetManifest.json',
    'AssetManifest.bin',
    'AssetManifest.bin.json',
    'MaterialIcons-Regular.otf',
}


def _pwa_root_dir() -> Path:
    return Path(os.environ.get('SONGBOOK_WEB_APP_DIR', 'static/app')).resolve()


def _serve_pwa_asset(asset_path: str) -> Response:
    root = _pwa_root_dir()
    index_file = root / 'index.html'
    if not index_file.is_file():
        return JSONResponse(
            status_code=503,
            content={
                'error': 'pwa_not_deployed',
                'detail': 'Songbook v2 Web PWA bundle is not present in SONGBOOK_WEB_APP_DIR.',
            },
        )

    rel = asset_path.lstrip('/')
    candidate = (root / rel).resolve() if rel else index_file
    try:
        candidate.relative_to(root)
    except ValueError:
        return JSONResponse(status_code=404, content={'error': 'not_found'})

    target = candidate if candidate.is_file() else index_file
    headers = (
        {
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'CDN-Cache-Control': 'no-store',
            'Cloudflare-CDN-Cache-Control': 'no-store',
        }
        if target.name in NO_CACHE_FILES
        else {'Cache-Control': 'public, max-age=3600'}
    )
    media_type, _ = mimetypes.guess_type(str(target))
    return FileResponse(str(target), media_type=media_type, headers=headers)


def _landing_root_dir() -> Path:
    return Path(os.environ.get('SONGBOOK_LANDING_DIR', 'static/landing')).resolve()


def _serve_landing_asset(asset_path: str) -> Response:
    root = _landing_root_dir()
    rel = asset_path.lstrip('/')
    candidate = (root / rel).resolve() if rel else (root / 'index.html').resolve()
    try:
        candidate.relative_to(root)
    except ValueError:
        return JSONResponse(status_code=404, content={'error': 'not_found'})
    if not candidate.is_file():
        return JSONResponse(status_code=404, content={'error': 'not_found'})
    media_type, _ = mimetypes.guess_type(str(candidate))
    if candidate.suffix == '.html':
        media_type = 'text/html; charset=utf-8'
    cache_control = (
        'public, max-age=300'
        if candidate.suffix == '.html'
        else 'public, max-age=86400'
    )
    return FileResponse(
        str(candidate),
        media_type=media_type,
        headers={'Cache-Control': cache_control},
    )


def setup_web_views(app: FastAPI):

    @app.get("/", tags=['ui'])
    def _landing_root_view():
        metric_request_webview_index.inc()
        return _serve_landing_asset('index.html')

    @app.get("/landing/{asset_path:path}", tags=['ui'])
    def _landing_asset_view(asset_path: str):
        return _serve_landing_asset(asset_path)

    @app.get("/app", tags=['ui'])
    def _pwa_app_no_slash():
        return RedirectResponse(url='/app/', status_code=302)

    @app.get("/app/", tags=['ui'])
    def _pwa_app_index():
        return _serve_pwa_asset('')

    @app.get("/app/{asset_path:path}", tags=['ui'])
    def _pwa_app_asset(asset_path: str):
        return _serve_pwa_asset(asset_path)

    @app.get("/s2/{file_id}", tags=['ui'])
    def _drive_share_redirect(file_id: str):
        if not DRIVE_SHARE_ID_RE.match(file_id):
            raise ValidationError('Invalid share link ID')
        return RedirectResponse(
            url=f'/app/#/s2/{file_id}',
            status_code=302,
            headers={
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'CDN-Cache-Control': 'no-store',
                'Cloudflare-CDN-Cache-Control': 'no-store',
            },
        )

    @app.get("/s", tags=['ui'])
    @app.get("/s/", tags=['ui'])
    def _inline_sb1_share_redirect():
        """Client-side fragment-preserving redirect from /s#SB1:... into the Web PWA."""
        html = (
            "<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>Opening Songbook Share...</title>"
            "<script>"
            "(function(){"
            "var hash=(window.location.hash||'').replace(/^#/,'');"
            "var search=window.location.search||'';"
            "if(hash.indexOf('SB1:')===0){"
            "window.location.replace('/app/#/s?d='+encodeURIComponent(hash));"
            "}else{"
            "window.location.replace('/app/#/s'+search+(window.location.hash||''));"
            "}"
            "})();"
            "</script></head><body>"
            "<p>Opening shared Songbook item... <a href='/app/'>Open Songbook</a></p>"
            "</body></html>"
        )
        return HTMLResponse(
            content=html,
            headers={
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'CDN-Cache-Control': 'no-store',
                'Cloudflare-CDN-Cache-Control': 'no-store',
            },
        )

    @app.get("/oauth/web", tags=['ui'])
    @app.get("/oauth/web/", tags=['ui'])
    def _web_oauth_callback():
        """Dedicated Web PWA Drive OAuth callback outside Android App Links `/app/`."""
        html = (
            "<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>Signing in to Songbook...</title>"
            "<script>"
            "(function(){"
            "window.location.replace('/app/'+(window.location.search||'')+(window.location.hash||''));"
            "})();"
            "</script></head><body>"
            "<p>Completing Google Drive sign-in... <a href='/app/'>Return to Songbook</a></p>"
            "</body></html>"
        )
        return HTMLResponse(
            content=html,
            headers={
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'CDN-Cache-Control': 'no-store',
                'Cloudflare-CDN-Cache-Control': 'no-store',
            },
        )

    @app.get("/oauth/android", tags=['ui'])
    @app.get("/oauth/android/", tags=['ui'])
    def _android_oauth_callback(request: Request):
        qs = request.url.query
        app_uri = f"songbook://oauth/android?{qs}" if qs else "songbook://oauth/android"
        full_url = str(request.url)
        escaped_app_uri = html_lib.escape(app_uri, quote=True)
        js_app_uri = _json_for_script(app_uri)
        js_full_url = _json_for_script(full_url)
        html = (
            "<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'>"
            "<meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>Return to Songbook</title>"
            "<style>body{font-family:system-ui,sans-serif;background:#181a1f;color:#f5f6fa;"
            "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:20px;}"
            ".card{max-width:420px;background:#242730;border-radius:14px;padding:24px;text-align:center;}"
            "a.btn,button{display:inline-block;margin:8px 4px;padding:12px 18px;border-radius:10px;"
            "border:none;font-size:15px;font-weight:600;cursor:pointer;text-decoration:none;}"
            ".primary{background:#1564C0;color:#fff;}.secondary{background:#343846;color:#f5f6fa;}"
            "</style></head><body><div class='card'>"
            "<h2>Return to Songbook</h2>"
            "<p>Google sign-in completed. Tap below to finish connecting Google Drive in Songbook.</p>"
            f"<a class='btn primary' href='{escaped_app_uri}'>Open Songbook</a>"
            "<button class='secondary' id='copyBtn' type='button'>Copy callback link</button>"
            "<script>"
            f"var appUri={js_app_uri};var fullUrl={js_full_url};"
            "setTimeout(function(){window.location.href=appUri;},150);"
            "document.getElementById('copyBtn').addEventListener('click',function(){"
            "navigator.clipboard&&navigator.clipboard.writeText(fullUrl);this.textContent='Copied!';"
            "});"
            "</script></div></body></html>"
        )
        return HTMLResponse(
            content=html,
            headers={
                'Cache-Control': 'no-cache, no-store, must-revalidate',
                'CDN-Cache-Control': 'no-store',
                'Cloudflare-CDN-Cache-Control': 'no-store',
            },
        )

    @app.get("/privacy", tags=['ui'])
    @app.get("/privacy/", tags=['ui'])
    def _privacy_policy_view():
        return FileResponse(
            'static/privacy.html',
            media_type='text/html; charset=utf-8',
            headers={'Cache-Control': 'public, max-age=3600'},
        )

    @app.get("/favicon.ico", tags=['ui'])
    def _favicon_view():
        return _serve_landing_asset('img/icon.png')

    @app.get("/ui", tags=['ui'])
    @app.get("/ui/", tags=['ui'])
    def _ui_home_redirect():
        return RedirectResponse(url='/app/', status_code=302)

    @app.get("/ui/editor/session/{session_id}", tags=['ui'])
    @app.get("/ui/editor/session/{session_id}/song/{song_id}", tags=['ui'])
    def _ui_editor_redirect(session_id: str, song_id: str | None = None):
        return RedirectResponse(url='/app/#/custom-songs', status_code=302)

    @app.get("/ui/cast/{session_id}/spectate", tags=['ui'])
    def _ui_cast_redirect(session_id: str):
        if CAST_SESSION_ID_RE.fullmatch(session_id):
            return RedirectResponse(url=f'/app/#/cast/{session_id}', status_code=302)
        return RedirectResponse(url='/app/#/cast', status_code=302)
