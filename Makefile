# Grind — build orchestration. Requires: xcodegen, full Xcode.app (not just CLT).
.DEFAULT_GOAL := help
SCHEME_APP  := Grind
SCHEME_KIT  := GrindKit
CONFIG      := Debug
# Build OUTSIDE the repo: ~/Documents is iCloud-synced, and iCloud stamps
# Finder metadata onto build products mid-build, which breaks codesign
# ("resource fork, Finder information, or similar detritus not allowed").
DERIVED     := $(HOME)/Library/Developer/GrindBuild
APPBUNDLE   := $(DERIVED)/Build/Products/$(CONFIG)/Grind.app
APPEX       := $(APPBUNDLE)/Contents/PlugIns/GrindWidget.appex
GROUPS_APP    := Sources/GrindApp/Grind.groups.entitlements
GROUPS_WIDGET := Sources/GrindWidget/GrindWidget.groups.entitlements

.PHONY: help gen build sign-groups test run lint clean reset

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-8s\033[0m %s\n", $$1, $$2}'

gen: ## Regenerate Grind.xcodeproj from project.yml
	xcodegen generate

build: gen ## Build the app (Debug) and inject the App Group entitlement
	xcodebuild -scheme $(SCHEME_APP) -configuration $(CONFIG) \
		-derivedDataPath $(DERIVED) build
	$(MAKE) sign-groups

sign-groups: ## Re-sign (ad-hoc) with the App Group so the widget can read the cache
	@echo "Injecting App Group entitlement via ad-hoc codesign…"
	@find "$(APPEX)/Contents/MacOS" -type f -name "*.dylib" \
		-exec codesign --force --sign - {} \; 2>/dev/null || true
	codesign --force --sign - --entitlements $(GROUPS_WIDGET) "$(APPEX)"
	codesign --force --sign - --entitlements $(GROUPS_APP) "$(APPBUNDLE)"

test: gen ## Run GrindKit unit tests (no network)
	xcodebuild -scheme $(SCHEME_KIT) -destination 'platform=macOS' \
		-derivedDataPath $(DERIVED) test

run: build ## Launch the built app
	open $(DERIVED)/Build/Products/$(CONFIG)/Grind.app

lint: ## Format + lint (requires swiftformat, swiftlint)
	swiftformat . && swiftlint

clean: ## Remove build artifacts
	rm -rf $(DERIVED) DerivedData

reset: clean ## Nuke generated project + build artifacts
	rm -rf Grind.xcodeproj
