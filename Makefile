.PHONY: build test app run release demo snapshots icon lint format clean

build:
	swift build

test:
	swift test

app:
	scripts/build-app.sh release

run: app
	open dist/Mufflr.app

# dist/Mufflr-AppleSilicon.dmg and dist/Mufflr-Intel.dmg, ready to attach to a GitHub release.
release:
	scripts/package-release.sh

# Runs against simulated headphones; no hardware needed.
demo:
	scripts/build-app.sh debug
	dist/Mufflr.app/Contents/MacOS/Mufflr --demo

# Renders every page to PNG files in dist/snapshots (debug builds only).
snapshots:
	swift build --product Mufflr
	"$$(swift build --show-bin-path)/Mufflr" --snapshots dist/snapshots

# Re-exports docs/assets/icon.png after editing Resources/AppIcon.icon in Icon Composer.
icon:
	"$$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool" Resources/AppIcon.icon \
		--export-image --output-file docs/assets/icon.png --platform macOS --rendition Default \
		--width 256 --height 256 --scale 2

lint:
	swift format lint --strict --recursive Sources Tests Package.swift

format:
	swift format --in-place --recursive Sources Tests Package.swift

clean:
	rm -rf .build dist
