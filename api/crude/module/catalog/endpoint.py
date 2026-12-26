from fastapi import FastAPI, Query

from crude.module.catalog import database, schemas


def setup_catalog_endpoints(app: FastAPI):

    @app.get('/api/v2/catalog/manifest', response_model=schemas.ManifestSchema, tags=['catalog-v2'])
    def _catalog_manifest() -> schemas.ManifestSchema:
        return database.get_manifest()

    @app.get('/api/v2/catalog/changes', response_model=schemas.ChangesSchema, tags=['catalog-v2'])
    def _catalog_changes(
        since_revision: int = Query(0, ge=0),
        cursor: str | None = Query(None),
        limit: int = Query(500, ge=1, le=1000),
    ) -> schemas.ChangesSchema:
        return database.list_changes(
            since_revision=since_revision,
            cursor=cursor,
            limit=limit,
        )

    @app.get('/api/v2/catalog/songs', response_model=schemas.SongListSchema, tags=['catalog-v2'])
    def _catalog_songs(
        language: str | None = Query(None),
        artist_id: list[str] | None = Query(None),
        artist: str | None = Query(None),
        q: str | None = Query(None),
        tag: list[str] | None = Query(None),
        chords_notation: int | None = Query(None),
        has_tabs: bool | None = Query(None),
        has_strumming: bool | None = Query(None),
        tempo_min: int | None = Query(None),
        tempo_max: int | None = Query(None),
        rank_min: float | None = Query(None),
        sort: str = Query('title'),
        cursor: str | None = Query(None),
        limit: int = Query(200, ge=1, le=500),
    ) -> schemas.SongListSchema:
        return database.list_songs(
            language=language,
            artist_ids=artist_id,
            artist=artist,
            q=q,
            tags=tag,
            chords_notation=chords_notation,
            has_tabs=has_tabs,
            has_strumming=has_strumming,
            tempo_min=tempo_min,
            tempo_max=tempo_max,
            rank_min=rank_min,
            sort=sort,
            cursor=cursor,
            limit=limit,
        )

    @app.get('/api/v2/catalog/songs/{song_id}', response_model=schemas.SongSchema, tags=['catalog-v2'])
    def _catalog_song(song_id: str) -> schemas.SongSchema:
        return database.get_song(song_id)

    @app.get('/api/v2/catalog/artists', response_model=schemas.ArtistListSchema, tags=['catalog-v2'])
    def _catalog_artists(
        q: str | None = Query(None),
        cursor: str | None = Query(None),
        limit: int = Query(200, ge=1, le=500),
    ) -> schemas.ArtistListSchema:
        return database.list_artists(q=q, cursor=cursor, limit=limit)

    @app.get('/api/v2/catalog/facets', response_model=schemas.FacetsSchema, tags=['catalog-v2'])
    def _catalog_facets() -> schemas.FacetsSchema:
        return database.get_facets()
