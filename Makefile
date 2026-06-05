APP    = Dockimizer
SCHEME = Dockimizer
OUT    = build

.PHONY: setup icon build install clean

setup:
	xcodegen generate

icon:
	swift scripts/make_icon.swift
	@for s in 16 32 64 128 256 512 1024; do \
		sips --resampleHeightWidth $$s $$s scripts/icon_1024.png \
			--out "Dockimizer/Assets.xcassets/AppIcon.appiconset/icon_$${s}.png" > /dev/null; \
		echo "  icon_$${s}.png"; \
	done

build: setup
	xcodebuild -project $(APP).xcodeproj \
		-scheme $(SCHEME) \
		-configuration Release \
		-derivedDataPath $(OUT) \
		build

install: build
	cp -Rf $(OUT)/Build/Products/Release/$(APP).app /Applications/
	@echo "Installed to /Applications/$(APP).app"
	@echo "Add to Login Items: System Settings → General → Login Items"

clean:
	rm -rf $(OUT)

.DEFAULT_GOAL := build
