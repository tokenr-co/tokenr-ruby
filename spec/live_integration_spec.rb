# frozen_string_literal: true

# Live integration tests — make real API calls and verify token extraction.
#
# These tests require real API keys and cost real money (fractions of a cent).
# They are SKIPPED by default. Run them explicitly:
#
#   OPENAI_API_KEY=sk-... ANTHROPIC_API_KEY=sk-ant-... bundle exec rspec spec/live_integration_spec.rb -fd
#
# Each test intercepts the Tokenr.track call (without sending to the server)
# and verifies extracted tokens match the raw provider response.

require "spec_helper"

RSpec.describe "Live integration", :live do
  let(:api_url) { "https://tokenr.co/api/v1/track" }
  let(:tracked_bodies) { [] }

  before do
    Tokenr.configure do |c|
      c.api_key = "test-live"
      c.async   = false
    end
    stub_request(:post, api_url)
      .to_return { |request| tracked_bodies << JSON.parse(request.body); { status: 200, body: '{"id":1}' } }
    # Allow real connections to provider APIs
    WebMock.allow_net_connect!(allow: [/openai\.com/, /anthropic\.com/])
  end

  after do
    WebMock.disable_net_connect!
  end

  describe "OpenAI", skip: (ENV["OPENAI_API_KEY"] ? false : "OPENAI_API_KEY not set") do
    it "extracts correct tokens from a real chat completion" do
      require "openai"

      client = OpenAI::Client.new(access_token: ENV["OPENAI_API_KEY"])
      tracked = Tokenr::Integrations::OpenAI.wrap(client, agent_id: "live-test")

      response = tracked.chat(parameters: {
        model: "gpt-4o-mini",
        messages: [{ role: "user", content: "Say exactly: hello" }],
        max_tokens: 10,
      })

      # Ground truth from raw response
      raw_prompt = response.dig("usage", "prompt_tokens")
      raw_completion = response.dig("usage", "completion_tokens")
      details = response.dig("usage", "prompt_tokens_details") || {}
      raw_cached = (details["cached_tokens"] || 0).to_i

      # What was sent to Tokenr
      body = tracked_bodies.last

      expect(body["input_tokens"]).to eq(raw_prompt - raw_cached)
      expect(body["output_tokens"]).to eq(raw_completion)
      expect(body.fetch("cache_read_tokens", 0)).to eq(raw_cached)
      expect(body["provider"]).to eq("openai")

      puts "\n  OpenAI: prompt=#{raw_prompt} completion=#{raw_completion} cached=#{raw_cached}"
      puts "  Tokenr: input=#{body['input_tokens']} output=#{body['output_tokens']} cache_read=#{body.fetch('cache_read_tokens', 0)}"
    end
  end

  describe "Anthropic", skip: (ENV["ANTHROPIC_API_KEY"] ? false : "ANTHROPIC_API_KEY not set") do
    it "extracts correct tokens from a real message" do
      require "anthropic"

      client = Anthropic::Client.new(api_key: ENV["ANTHROPIC_API_KEY"])
      tracked = Tokenr::Integrations::Anthropic.wrap(client, agent_id: "live-test")

      response = tracked.messages(
        model: "claude-haiku-4-5-20251001",
        max_tokens: 10,
        messages: [{ role: "user", content: "Say exactly: hello" }],
      )

      # Ground truth
      raw_input = response.usage.input_tokens
      raw_output = response.usage.output_tokens
      raw_cache_write = (response.usage.respond_to?(:cache_creation_input_tokens) ?
                          response.usage.cache_creation_input_tokens : 0).to_i
      raw_cache_read = (response.usage.respond_to?(:cache_read_input_tokens) ?
                         response.usage.cache_read_input_tokens : 0).to_i

      # What was sent to Tokenr
      body = tracked_bodies.last

      expect(body["input_tokens"]).to eq(raw_input)
      expect(body["output_tokens"]).to eq(raw_output)
      expect(body.fetch("cache_write_tokens", 0)).to eq(raw_cache_write)
      expect(body.fetch("cache_read_tokens", 0)).to eq(raw_cache_read)
      expect(body["provider"]).to eq("anthropic")

      puts "\n  Anthropic: input=#{raw_input} output=#{raw_output} cache_write=#{raw_cache_write} cache_read=#{raw_cache_read}"
      puts "  Tokenr:    input=#{body['input_tokens']} output=#{body['output_tokens']} cache_write=#{body.fetch('cache_write_tokens', 0)} cache_read=#{body.fetch('cache_read_tokens', 0)}"
    end

    it "extracts cache tokens from a large system prompt" do
      require "anthropic"

      client = Anthropic::Client.new(api_key: ENV["ANTHROPIC_API_KEY"])
      tracked = Tokenr::Integrations::Anthropic.wrap(client, agent_id: "live-test")

      # ~5000 tokens of padding to trigger caching
      big_system = "The quick brown fox jumped over the lazy dog. " * 500

      response = tracked.messages(
        model: "claude-sonnet-4-20250514",
        max_tokens: 5,
        system: [{ type: "text", text: big_system, cache_control: { type: "ephemeral" } }],
        messages: [{ role: "user", content: "Say hi" }],
      )

      body = tracked_bodies.last
      raw_cache_write = (response.usage.respond_to?(:cache_creation_input_tokens) ?
                          response.usage.cache_creation_input_tokens : 0).to_i
      raw_cache_read = (response.usage.respond_to?(:cache_read_input_tokens) ?
                         response.usage.cache_read_input_tokens : 0).to_i

      expect(body.fetch("cache_write_tokens", 0)).to eq(raw_cache_write)
      expect(body.fetch("cache_read_tokens", 0)).to eq(raw_cache_read)

      total_cache = raw_cache_write + raw_cache_read
      expect(total_cache).to be > 0,
        "Expected cache_write or cache_read > 0 with ~5000 token system prompt"

      puts "\n  Anthropic cache test:"
      puts "    Raw: input=#{response.usage.input_tokens} cache_write=#{raw_cache_write} cache_read=#{raw_cache_read}"
      puts "    Tokenr: input=#{body['input_tokens']} cache_write=#{body.fetch('cache_write_tokens', 0)} cache_read=#{body.fetch('cache_read_tokens', 0)}"
    end
  end
end
