# Changelog

All notable changes to the Tokenr Ruby SDK will be documented here.

## [0.1.0] - 2025-02-22

### Added
- Initial release
- `Tokenr.configure` block-style configuration
- `Tokenr.track` for manual tracking
- `Tokenr.track_batch` for bulk tracking
- `Tokenr::Integrations::OpenAI.wrap` — auto-tracks chat, completions, and embeddings
- `Tokenr::Integrations::Anthropic.wrap` — auto-tracks messages
- Async batched delivery via background `Thread` — zero runtime dependencies
- `Tokenr.costs` and related query helpers
