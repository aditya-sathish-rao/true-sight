PACKAGES := TrueSightCore TrueSightIngestTailer TrueSightIngestProxy TrueSightWallets TrueSightUI TrueSightStateStore
FORMAT_PATHS := App/TrueSightMenuBarApp Widget/TrueSightWidget Widget/TrueSightWidgetTests Widget/Package.swift Packages/*/Sources Packages/*/Tests Packages/*/Package.swift
APP := build/Build/Products/Debug/True Sight.app

.PHONY: project build run stop test lint format release

project:
	xcodegen generate

build: project
	xcodebuild -project TrueSight.xcodeproj -scheme TrueSight -destination 'platform=macOS' \
		-derivedDataPath build build

run: build stop
	open "$(APP)"

stop:
	-pkill -f 'True Sight.app/Contents/MacOS/True Sight'

test:
	@for p in $(PACKAGES); do echo "== $$p"; swift test --package-path Packages/$$p || exit 1; done
	@echo "== Widget"
	swift test --package-path Widget --scratch-path build/widget-tests

lint:
	swiftlint lint --strict
	swift-format lint --strict --recursive $(FORMAT_PATHS)

format:
	swift-format format --in-place --recursive $(FORMAT_PATHS)

release:
	./scripts/release.sh
