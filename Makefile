.PHONY: build test app run demo snapshots lint format clean

build:
	swift build

test:
	swift test

app:
	scripts/build-app.sh release

run: app
	open dist/Mufflr.app

# Runs against simulated headphones; no hardware needed.
demo:
	scripts/build-app.sh debug
	dist/Mufflr.app/Contents/MacOS/Mufflr --demo

# Renders every page to PNG files in dist/snapshots (debug builds only).
snapshots:
	swift build --product Mufflr
	"$$(swift build --show-bin-path)/Mufflr" --snapshots dist/snapshots

lint:
	swift format lint --strict --recursive Sources Tests Package.swift

format:
	swift format --in-place --recursive Sources Tests Package.swift

clean:
	rm -rf .build dist
