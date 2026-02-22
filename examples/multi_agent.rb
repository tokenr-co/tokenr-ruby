# frozen_string_literal: true

# Multi-agent tracking example
# Shows per-agent and per-feature cost attribution.
#
# Requires: gem install openai anthropic tokenr

require "openai"
require "anthropic"
require "tokenr"

Tokenr.configure do |c|
  c.api_key = ENV.fetch("TOKENR_TOKEN")
end

openai_client    = OpenAI::Client.new(access_token: ENV.fetch("OPENAI_API_KEY"))
anthropic_client = Anthropic::Client.new(api_key: ENV.fetch("ANTHROPIC_API_KEY"))

support_bot = Tokenr::Integrations::OpenAI.wrap(
  openai_client,
  agent_id:     "customer-support",
  feature_name: "support-chat"
)

content_bot = Tokenr::Integrations::Anthropic.wrap(
  anthropic_client,
  agent_id:     "content-writer",
  feature_name: "blog-generation"
)

# Each call's cost is attributed to its respective agent in Tokenr
puts "Support Bot:"
r1 = support_bot.chat(parameters: {
  model:    "gpt-4o",
  messages: [{ role: "user", content: "How do I reset my password?" }]
})
puts r1.dig("choices", 0, "message", "content")

puts "\nContent Bot:"
r2 = content_bot.messages(
  model:      "claude-opus-4-5",
  max_tokens: 256,
  messages:   [{ role: "user", content: "Write one sentence about AI safety." }]
)
puts r2.content.first.text

puts "\nCosts tracked by agent — check your Tokenr dashboard."
