# frozen_string_literal: true

require_relative "lib/tokenr/version"

Gem::Specification.new do |spec|
  spec.name    = "tokenr-ruby"
  spec.version = Tokenr::VERSION
  spec.authors = ["Tokenr"]
  spec.email   = ["support@tokenr.co"]

  spec.summary     = "Automatic LLM cost tracking for OpenAI, Anthropic, and more"
  spec.description = "Track and attribute LLM costs across OpenAI, Anthropic, and other " \
                     "providers. Async by default, never slows down your app. Supports " \
                     "per-request attribution by agent, feature, team, and custom tags."
  spec.homepage    = "https://tokenr.co"
  spec.license     = "MIT"

  spec.required_ruby_version = ">= 3.0"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/tokenr-co/tokenr-ruby"
  spec.metadata["changelog_uri"]   = "https://github.com/tokenr-co/tokenr-ruby/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files         = Dir["lib/**/*", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  spec.require_paths = ["lib"]

  # No runtime dependencies — uses Ruby stdlib only (Thread, Mutex, Net::HTTP)
end
