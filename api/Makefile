.PHONY: deploy deploy-pwa deploy-with-data build run venv test

RELEASE_VERSION ?= 2.2.0
local_image_name ?= songbook-api-v2

venv:
	uv venv venv &&\
	. venv/bin/activate &&\
	uv pip install -r requirements.txt -r requirements-dev.txt &&\
	uv pip install -e .
	@echo Activate your venv:
	@echo . venv/bin/activate

lint:
	-python -m mypy --ignore-missing-imports crude
	-python -m flake8 --ignore E501 --per-file-ignores="__init__.py:F401" crude
	-python -m pylint --disable=R,C,W crude

build:
	DOCKER_BUILDKIT=1 DOCKER_SCAN_SUGGEST=false docker compose build \
		--build-arg GIT_VERSION="`git describe --long --tags --dirty --always`" \
		--build-arg RELEASE_VERSION="${RELEASE_VERSION}"

run:
	DJANGO_SETTINGS_MODULE="crude.djangoapp.settings" AUTH="off" \
		python -u crude/main.py

run-docker: build
	-docker compose run -it --rm --service-ports ${local_image_name}

test:
	DJANGO_SETTINGS_MODULE="crude.djangoapp.settings" python -m pytest -vv --tb=short -ra $(test)

clean:
	docker compose rm -f


db-recreate:
	rm -f db/crude.sqlite
	python crude/djangoapp/manage.py makemigrations djangoapp
	python crude/djangoapp/manage.py migrate
	python crude/djangoapp/manage.py createsuperuser --email ""

db-recreate-migrations:
	rm -f db/crude.sqlite
	rm -rf crude/djangoapp/migrations
	python crude/djangoapp/manage.py makemigrations djangoapp
	python crude/djangoapp/manage.py migrate
	python crude/djangoapp/manage.py createsuperuser --email ""

db-add-migration:
	python crude/djangoapp/manage.py makemigrations djangoapp
	python crude/djangoapp/manage.py migrate


deploy:
	./deploy/deploy.sh

deploy-pwa:
	./deploy/deploy_pwa.sh

deploy-with-data:
	./deploy/deploy.sh --with-data

backup-data:
	@: "$${DEPLOY_HOST:?set DEPLOY_HOST}" "$${REMOTE_DIR:?set REMOTE_DIR}"
	scp "$${DEPLOY_HOST}:$${REMOTE_DIR}/volumes/db/crude.sqlite" db


test-create-editor-session:
	curl -X POST -H "Content-Type: application/json" -d '{"device_id": "00000000000000000000000000000000"}' http://localhost:8000/api/editor/session

test-create-cast-session:
	curlie -X POST http://localhost:8000/api/cast \
		-H "Content-Type: application/json" \
		-H "X-Songbook-Device-Id: 00000000000000000000000000000000" \
		-d '{"member_name": "Johny"}'

test-cast-select-song:
	curlie -X POST http://localhost:8000/api/cast/809102/song \
		-H "Content-Type: application/json" \
		-H "X-Songbook-Device-Id: 00000000000000000000000000000000" \
		-d '{"id": "1", "title": "Doop", "artist": "Johny Silverhand", "content": "TXT [a F C G]", "chords_notation_id": 1}'

test-cast-scroll:
	curlie -X POST http://localhost:8000/api/cast/809102/scroll \
		-H "Content-Type: application/json" \
		-H "X-Songbook-Device-Id: 00000000000000000000000000000000" \
		-d '{"mode": "3", "view_start": "0", "view_end": "1", "visible_text": "TXT [a F C G]\nLine 2\nIn fact, it is actually a Very Very very long text, indeed"}'
