# frozen_string_literal: true

# Basic OpenAI tracking example
# Requires: gem install openai tokenr

require "openai"
require "tokenr"

Tokenr.configure do |c|
  c.api_key = ENV.fetch("TOKENR_TOKEN")
  c.async   = false  # synchronous for this demo so we see output immediately
end

client  = OpenAI::Client.new(access_token: ENV.fetch("OPENAI_API_KEY"))
tracked = Tokenr::Integrations::OpenAI.wrap(client, agent_id: "demo-bot")

response = tracked.chat(parameters: {
  model:    "gpt-4o",
  messages: [
    { role: "system",  content: "You are a helpful assistant." },
    { role: "user",    content: "What is the capital of France?" }
  ]
})

puts response.dig("choices", 0, "message", "content")
puts "\nTokens used: #{response.dig("usage", "total_tokens")}"
puts "Cost tracked to Tokenr!"
