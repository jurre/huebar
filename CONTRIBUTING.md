# Contributing to HueBar

Thanks for your interest in contributing! HueBar is a small project and contributions of all sizes are welcome.

## Getting Started

1. Fork and clone the repo
2. Build: `swift build`
3. Run: `swift run`
4. Run tests: `swift test`

Requires macOS 15 (Sequoia) or later and Xcode 26.4+ (Swift 6.3+).

## Development with Mock Bridges

You don't need a real Hue Bridge to work on the UI. HueBar includes a mock bridge server:

```bash
# Start two mock bridges (Upstairs on :8080, Downstairs on :8081)
./scripts/mock-bridges.sh

# Or run a single bridge with custom config
swift run HueMockBridge --port 8080 --name "Test" --rooms "Kitchen:kitchen:3,Office:office:2"
```

In HueBar, enter `127.0.0.1:8080` as a manual IP to connect to a mock bridge. The mock server logs all incoming requests to stdout.

## Making Changes

- Create a branch from `main`
- Keep changes focused — one feature or fix per PR
- Follow existing code style: `@Observable` + `@MainActor` for service classes, Swift 6 strict concurrency
- Add tests where practical

## Submitting a Pull Request

1. Push your branch and open a PR against `main`
2. Describe what you changed and why
3. If it's a UI change, include a screenshot

## Releases

Releases are automatically created when changes are pushed to `main` that modify source code, resources, or package dependencies. The release workflow:

1. Auto-increments the patch version from the latest semver tag (e.g., `v0.1.0` → `v0.1.1`)
2. Builds a release binary with `swift build -c release`
3. Creates an ad-hoc signed `.app` bundle and packages it as `HueBar.zip`
4. Generates release notes from commits since the last release
5. Publishes a GitHub release with the version tag and binary asset

To manually trigger a release, push a commit that changes files in:
- `Sources/**`
- `Resources/**`
- `Package.swift`
- `Package.resolved`

The workflow will skip creating a release if the generated version tag already exists.

## Reporting Issues

Found a bug or have a feature idea? [Open an issue](https://github.com/jurre/huebar/issues/new). Include steps to reproduce for bugs, or a clear description for feature requests.

## Code of Conduct

Be kind and constructive. We're all here to make a nice little app.
