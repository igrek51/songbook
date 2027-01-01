.PHONY: mkdocs-local mkdocs-push \
	fl-get codegen analyze test test-golden web-run web-build web-serve \
	web-screenshots web-sync-api web-deploy api-deploy fdroid-check seed-catalog \
	linux-run linux-build apk-debug apk-release apk-foss-release aab-release apk-install \
	android-deploy android-run android-run-debug clean

FLUTTER_DIR := flutter
FLUTTER := flutter

ANDROID_HOME ?= /opt/android-sdk
export ANDROID_HOME
export ANDROID_SDK_ROOT ?= $(ANDROID_HOME)
ifneq ($(wildcard /opt/flutter/bin/flutter),)
export PATH := /opt/flutter/bin:$(PATH)
endif
JAVA_HOME ?= /usr/lib/jvm/java-21-openjdk-amd64
ADB := $(ANDROID_HOME)/platform-tools/adb

APP_VERSION := $(shell awk '/^version:/ {print $$2}' $(FLUTTER_DIR)/pubspec.yaml | cut -d+ -f1)
APP_GIT_DESCRIBE := $(shell git describe --tags --always --dirty 2>/dev/null || echo unknown)
APP_BUILD_TIME := $(shell date -u "+%Y-%m-%d %H:%M UTC")
DART_DEFINES := --dart-define=APP_VERSION="$(APP_VERSION)" --dart-define=APP_GIT_DESCRIBE="$(APP_GIT_DESCRIBE)" --dart-define=APP_BUILD_TIME="$(APP_BUILD_TIME)"

# --- Docs ---

mkdocs-local:
	mkdocs serve

mkdocs-push:
	mkdocs gh-deploy --force --clean --remote-branch gh-pages --remote-name origin --no-history --verbose

# --- General ---

fl-get:
	cd $(FLUTTER_DIR) && $(FLUTTER) pub get

codegen:
	cd $(FLUTTER_DIR) && dart run build_runner build

analyze:
	cd $(FLUTTER_DIR) && dart analyze --fatal-infos

test:
	cd $(FLUTTER_DIR) && $(FLUTTER) test

test-golden:
	cd $(FLUTTER_DIR) && $(FLUTTER) test --update-goldens test/golden/

fdroid-check:
	python3 scripts/fdroid_check.py

seed-catalog:
	python3 scripts/generate_seed.py

clean:
	cd $(FLUTTER_DIR) && $(FLUTTER) clean

# --- Web ---

web-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run -d chrome $(DART_DEFINES)

web-build:
	cd $(FLUTTER_DIR) && $(FLUTTER) build web --release --base-href=/app/ --no-web-resources-cdn --no-wasm-dry-run $(DART_DEFINES)

web-serve: web-build
	python3 -c "import http.server, socketserver, pathlib, functools; \
	root = pathlib.Path('$(FLUTTER_DIR)/build/web').resolve(); \
	class H(http.server.SimpleHTTPRequestHandler): \
		def translate_path(self, p): \
			c = p.split('?',1)[0]; r = c[5:] if c.startswith('/app/') else c.lstrip('/'); \
			f = (root / r).resolve(); \
			return str(f) if f.is_file() and str(f).startswith(str(root)) else str(root / 'index.html'); \
	print('Serving http://127.0.0.1:8080/app/'); \
	socketserver.TCPServer(('0.0.0.0', 8080), functools.partial(H, directory=str(root))).serve_forever()"

web-screenshots: web-build
	python3 scripts/web_screenshots.py

DEPLOY_CONFIG_FILE ?= $(abspath $(firstword $(wildcard api/deploy/deploy.env)))
export DEPLOY_CONFIG_FILE

web-sync-api: web-build
	python3 scripts/sync_pwa_to_api.py

web-deploy: web-sync-api
	./api/deploy/deploy_pwa.sh

# --- API ---

api-deploy:
	./api/deploy/deploy.sh

# --- Linux ---

linux-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run -d linux $(DART_DEFINES)

linux-build:
	cd $(FLUTTER_DIR) && $(FLUTTER) build linux --release $(DART_DEFINES)

# --- Android ---

apk-debug:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --debug --flavor play $(DART_DEFINES)

apk-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --release --flavor play $(DART_DEFINES)

apk-foss-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --release --flavor foss --dart-define=FOSS_BUILD=true $(DART_DEFINES)

aab-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build appbundle --release --flavor play $(DART_DEFINES)

apk-install:
	$(ADB) install -r $(FLUTTER_DIR)/build/app/outputs/flutter-apk/app-play-release.apk

android-deploy: apk-release apk-install

android-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run --flavor play --device-id "$${DEVICE:-$$($(ADB) devices | awk 'NR>1 && $$2=="device" {print $$1; exit}')}" --release $(DART_DEFINES)

android-run-debug:
	cd $(FLUTTER_DIR) && $(FLUTTER) run --flavor play --device-id "$${DEVICE:-$$($(ADB) devices | awk 'NR>1 && $$2=="device" {print $$1; exit}')}" --debug $(DART_DEFINES)
