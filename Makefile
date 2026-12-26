.PHONY: setup build test install app list-emulators start-emulator run-emulator \
	fl-get fl-codegen fl-analyze fl-test fl-test-golden fl-web-run fl-web-build fl-web-serve \
	fl-web-screenshots fl-web-sync-api fl-web-deploy fl-api-deploy fl-fdroid-check fl-seed-catalog \
	fl-linux-run fl-linux-build fl-apk-debug fl-apk-release fl-apk-foss-release fl-aab-release fl-apk-install \
	fl-android-deploy fl-android-run fl-android-run-debug fl-clean

FLUTTER_DIR := flutter
FLUTTER := flutter

ANDROID_HOME ?= /opt/android-sdk
export ANDROID_HOME
export ANDROID_SDK_ROOT ?= $(ANDROID_HOME)
ifneq ($(wildcard /opt/flutter/bin/flutter),)
export PATH := /opt/flutter/bin:$(PATH)
endif
JAVA_HOME ?= /usr/lib/jvm/java-21-openjdk-amd64
GRADLE := JAVA_HOME=$(JAVA_HOME) ./gradlew
ADB := $(ANDROID_HOME)/platform-tools/adb

setup:
	python3 -m venv venv &&\
	. venv/bin/activate &&\
	pip install --upgrade pip setuptools &&\
	pip install -r requirements-dev.txt

mkdocs-local:
	mkdocs serve

mkdocs-push:
	mkdocs gh-deploy --force --clean --remote-branch gh-pages --remote-name origin --no-history --verbose

# Build a debug APK
build:
	$(GRADLE) assembleDebug

# Build a release APK
build-release:
	$(GRADLE) assembleRelease

# Run unit tests
test:
	$(GRADLE) testDebugUnitTest

# Build and Install a debug APK on a connected device
install:
	$(GRADLE) installDebug

install-apk:
	$(ADB) install app/build/outputs/apk/debug/app-debug.apk

list-emulators:
	$(ANDROID_HOME)/emulator/emulator -list-avds

start-emulator:
	$(ANDROID_HOME)/emulator/emulator -avd $$($(ANDROID_HOME)/emulator/emulator -list-avds | head -1) -no-window -no-audio &

run-emulator: build install-apk
	$(ADB) shell am start -n igrek.songbook/.activity.SplashScreenActivity

# --- Songbook v2 (Flutter) ---

fl-get:
	cd $(FLUTTER_DIR) && $(FLUTTER) pub get

fl-codegen:
	cd $(FLUTTER_DIR) && dart run build_runner build

fl-analyze:
	cd $(FLUTTER_DIR) && dart analyze --fatal-infos

fl-test:
	cd $(FLUTTER_DIR) && $(FLUTTER) test

fl-test-golden:
	cd $(FLUTTER_DIR) && $(FLUTTER) test --update-goldens test/golden/

fl-web-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run -d chrome

fl-web-build:
	cd $(FLUTTER_DIR) && $(FLUTTER) build web --release --base-href=/app/ --no-web-resources-cdn --no-wasm-dry-run

fl-web-serve: fl-web-build
	python3 -c "import http.server, socketserver, pathlib, functools; \
	root = pathlib.Path('$(FLUTTER_DIR)/build/web').resolve(); \
	class H(http.server.SimpleHTTPRequestHandler): \
		def translate_path(self, p): \
			c = p.split('?',1)[0]; r = c[5:] if c.startswith('/app/') else c.lstrip('/'); \
			f = (root / r).resolve(); \
			return str(f) if f.is_file() and str(f).startswith(str(root)) else str(root / 'index.html'); \
	print('Serving http://127.0.0.1:8080/app/'); \
	socketserver.TCPServer(('0.0.0.0', 8080), functools.partial(H, directory=str(root))).serve_forever()"

fl-web-screenshots: fl-web-build
	python3 scripts/web_screenshots.py

DEPLOY_CONFIG_FILE ?= $(abspath $(firstword $(wildcard api/deploy/deploy.env)))
export DEPLOY_CONFIG_FILE

fl-web-sync-api: fl-web-build
	python3 scripts/sync_pwa_to_api.py

fl-web-deploy: fl-web-sync-api
	./api/deploy/deploy_pwa.sh

fl-api-deploy:
	./api/deploy/deploy.sh

fl-fdroid-check:
	python3 scripts/fdroid_check.py

fl-seed-catalog:
	python3 scripts/generate_seed.py

fl-linux-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run -d linux

fl-linux-build:
	cd $(FLUTTER_DIR) && $(FLUTTER) build linux --release

fl-apk-debug:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --debug --flavor play

fl-apk-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --release --flavor play

fl-apk-foss-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build apk --release --flavor foss

fl-aab-release:
	cd $(FLUTTER_DIR) && $(FLUTTER) build appbundle --release --flavor play

fl-apk-install:
	$(ADB) install -r $(FLUTTER_DIR)/build/app/outputs/flutter-apk/app-play-release.apk

fl-android-deploy: fl-apk-release fl-apk-install

fl-android-run:
	cd $(FLUTTER_DIR) && $(FLUTTER) run --flavor play --device-id "$${DEVICE:-$$($(ADB) devices | awk 'NR>1 && $$2=="device" {print $$1; exit}')}" --release

fl-android-run-debug:
	cd $(FLUTTER_DIR) && $(FLUTTER) run --flavor play --device-id "$${DEVICE:-$$($(ADB) devices | awk 'NR>1 && $$2=="device" {print $$1; exit}')}" --debug

fl-clean:
	cd $(FLUTTER_DIR) && $(FLUTTER) clean
