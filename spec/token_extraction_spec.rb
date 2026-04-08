# frozen_string_literal: true

require "spec_helper"
require "ostruct"

# These tests verify that the OpenAI and Anthropic integration wrappers
# correctly extract token usage (including cache tokens) from provider
# responses and pass the right values to Tokenr.track.
#
# No real API calls — responses are mock hashes/objects matching what
# each provider actually returns.

RSpec.describe "Token extraction" do
  let(:api_url) { "https://tokenr.co/api/v1/track" }
  let(:tracked_bodies) { [] }

  before do
    Tokenr.configure do |c|
      c.api_key = "test-token"
      c.async   = false
    end
    stub_request(:post, api_url)
      .to_return { |request| tracked_bodies << JSON.parse(request.body); { status: 200, body: '{"id":1}' } }
  end

  # ── Helper: build mock OpenAI response hash ─────────────────────
  def openai_response(model:, prompt_tokens:, completion_tokens:, cached_tokens: 0)
    response = {
      "model" => model,
      "usage" => {
        "prompt_tokens" => prompt_tokens,
        "completion_tokens" => completion_tokens,
        "total_tokens" => prompt_tokens + completion_tokens,
      },
    }
    if cached_tokens > 0
      response["usage"]["prompt_tokens_details"] = { "cached_tokens" => cached_tokens }
    end
    response
  end

  # ── Helper: build mock Anthropic response object ────────────────
  # Uses OpenStruct so respond_to? works naturally.
  def anthropic_response(model:, input_tokens:, output_tokens:,
                         cache_creation: 0, cache_read: 0)
    attrs = { input_tokens: input_tokens, output_tokens: output_tokens }
    attrs[:cache_creation_input_tokens] = cache_creation if cache_creation > 0
    attrs[:cache_read_input_tokens] = cache_read if cache_read > 0
    usage = OpenStruct.new(attrs)

    response_attrs = { model: model, usage: usage }
    OpenStruct.new(response_attrs)
  end

  def last_tracked_body
    tracked_bodies.last
  end

  # ══════════════════════════════════════════════════════════════════
  # OpenAI integration
  # ══════════════════════════════════════════════════════════════════
  describe Tokenr::Integrations::OpenAI do
    let(:mock_client) { double("OpenAI::Client") }
    let(:wrapper) { described_class.wrap(mock_client, agent_id: "test-bot") }

    describe "basic request without caching" do
      it "extracts input and output tokens correctly" do
        response = openai_response(model: "gpt-4o", prompt_tokens: 1500, completion_tokens: 300)
        allow(mock_client).to receive(:chat).and_return(response)

        wrapper.chat(parameters: { model: "gpt-4o", messages: [] })

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(1500)
        expect(body["output_tokens"]).to eq(300)
        expect(body["cache_read_tokens"]).to be_nil
      end
    end

    describe "request with prompt cache" do
      it "separates cached tokens from input tokens" do
        response = openai_response(model: "gpt-4o", prompt_tokens: 2000,
                                   completion_tokens: 500, cached_tokens: 1200)
        allow(mock_client).to receive(:chat).and_return(response)

        wrapper.chat(parameters: { model: "gpt-4o", messages: [] })

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(800)          # 2000 - 1200
        expect(body["output_tokens"]).to eq(500)
        expect(body["cache_read_tokens"]).to eq(1200)
      end
    end

    describe "all tokens cached" do
      it "reports zero input tokens and full cache_read" do
        response = openai_response(model: "gpt-4o", prompt_tokens: 3000,
                                   completion_tokens: 200, cached_tokens: 3000)
        allow(mock_client).to receive(:chat).and_return(response)

        wrapper.chat(parameters: { model: "gpt-4o", messages: [] })

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(0)
        expect(body["cache_read_tokens"]).to eq(3000)
      end
    end

    describe "no prompt_tokens_details in response" do
      it "treats all prompt tokens as non-cached" do
        response = openai_response(model: "gpt-3.5-turbo", prompt_tokens: 500, completion_tokens: 100)
        allow(mock_client).to receive(:chat).and_return(response)

        wrapper.chat(parameters: { model: "gpt-3.5-turbo", messages: [] })

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(500)
        expect(body["cache_read_tokens"]).to be_nil
      end
    end

    describe "provider detection" do
      it "detects MiniMax from uri_base" do
        allow(mock_client).to receive(:instance_variable_get).with(:@uri_base).and_return("https://api.minimax.io/v1/")
        allow(mock_client).to receive(:instance_variable_get).with(:@api_base).and_return(nil)
        allow(mock_client).to receive(:instance_variable_get).with(:@base_url).and_return(nil)
        minimax_wrapper = described_class.wrap(mock_client, agent_id: "test")

        response = openai_response(model: "MiniMax-M1", prompt_tokens: 1000, completion_tokens: 500)
        allow(mock_client).to receive(:chat).and_return(response)

        minimax_wrapper.chat(parameters: { model: "MiniMax-M1", messages: [] })

        body = last_tracked_body
        expect(body["provider"]).to eq("minimax")
      end

      it "allows explicit provider override" do
        custom_wrapper = described_class.wrap(mock_client, agent_id: "test", provider: "custom-llm")

        response = openai_response(model: "custom-model", prompt_tokens: 100, completion_tokens: 50)
        allow(mock_client).to receive(:chat).and_return(response)

        custom_wrapper.chat(parameters: { model: "custom-model", messages: [] })

        body = last_tracked_body
        expect(body["provider"]).to eq("custom-llm")
      end
    end

    describe "embeddings" do
      it "tracks prompt_tokens as input, zero output" do
        response = {
          "model" => "text-embedding-3-small",
          "usage" => { "prompt_tokens" => 256, "total_tokens" => 256 },
        }
        allow(mock_client).to receive(:embeddings).and_return(response)

        wrapper.embeddings(parameters: { model: "text-embedding-3-small", input: "hello" })

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(256)
        expect(body["output_tokens"]).to eq(0)
      end
    end
  end

  # ══════════════════════════════════════════════════════════════════
  # Anthropic integration
  # ══════════════════════════════════════════════════════════════════
  describe Tokenr::Integrations::Anthropic do
    let(:mock_client) { double("Anthropic::Client") }
    let(:mock_messages) { double("messages") }
    let(:wrapper) { described_class.wrap(mock_client, agent_id: "test-bot") }

    before do
      allow(mock_client).to receive(:messages).and_return(mock_messages)
    end

    describe "basic request without caching" do
      it "extracts input and output tokens" do
        response = anthropic_response(model: "claude-sonnet-4-20250514",
                                      input_tokens: 2000, output_tokens: 800)
        allow(mock_messages).to receive(:create).and_return(response)

        wrapper.messages(model: "claude-sonnet-4-20250514",
                         messages: [{ role: "user", content: "hi" }])

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(2000)
        expect(body["output_tokens"]).to eq(800)
        expect(body["provider"]).to eq("anthropic")
        expect(body["cache_write_tokens"]).to be_nil
        expect(body["cache_read_tokens"]).to be_nil
      end
    end

    describe "request with cache write" do
      it "extracts cache_creation_input_tokens" do
        response = anthropic_response(model: "claude-sonnet-4-20250514",
                                      input_tokens: 500, output_tokens: 300,
                                      cache_creation: 4000)
        allow(mock_messages).to receive(:create).and_return(response)

        wrapper.messages(model: "claude-sonnet-4-20250514",
                         messages: [{ role: "user", content: "hi" }])

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(500)
        expect(body["cache_write_tokens"]).to eq(4000)
        expect(body["cache_read_tokens"]).to be_nil
      end
    end

    describe "request with cache read" do
      it "extracts cache_read_input_tokens" do
        response = anthropic_response(model: "claude-opus-4-6",
                                      input_tokens: 200, output_tokens: 1000,
                                      cache_read: 15000)
        allow(mock_messages).to receive(:create).and_return(response)

        wrapper.messages(model: "claude-opus-4-6",
                         messages: [{ role: "user", content: "hi" }])

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(200)
        expect(body["output_tokens"]).to eq(1000)
        expect(body["cache_read_tokens"]).to eq(15000)
      end
    end

    describe "request with both cache read and write" do
      it "extracts both cache token types" do
        response = anthropic_response(model: "claude-sonnet-4-20250514",
                                      input_tokens: 300, output_tokens: 600,
                                      cache_creation: 2000, cache_read: 10000)
        allow(mock_messages).to receive(:create).and_return(response)

        wrapper.messages(model: "claude-sonnet-4-20250514",
                         messages: [{ role: "user", content: "hi" }])

        body = last_tracked_body
        expect(body["input_tokens"]).to eq(300)
        expect(body["cache_write_tokens"]).to eq(2000)
        expect(body["cache_read_tokens"]).to eq(10000)
      end
    end
  end

  # ══════════════════════════════════════════════════════════════════
  # Cost accuracy: verify token payloads produce correct server cost
  # ══════════════════════════════════════════════════════════════════
  describe "cost accuracy" do
    def expected_cost(input:, output:, cache_read: 0, cache_write: 0,
                      input_rate:, output_rate:, cache_read_rate: 0, cache_write_rate: 0)
      (input.to_f / 1_000_000) * input_rate +
        (output.to_f / 1_000_000) * output_rate +
        (cache_read.to_f / 1_000_000) * cache_read_rate +
        (cache_write.to_f / 1_000_000) * cache_write_rate
    end

    it "GPT-4o with cache produces correct cost" do
      mock_client = double("OpenAI::Client")
      wrapper = Tokenr::Integrations::OpenAI.wrap(mock_client, agent_id: "test")

      response = openai_response(model: "gpt-4o", prompt_tokens: 2000,
                                 completion_tokens: 500, cached_tokens: 1200)
      allow(mock_client).to receive(:chat).and_return(response)
      wrapper.chat(parameters: { model: "gpt-4o", messages: [] })

      body = last_tracked_body
      cost = expected_cost(
        input: body["input_tokens"], output: body["output_tokens"],
        cache_read: body["cache_read_tokens"] || 0,
        input_rate: 2.5, output_rate: 10.0, cache_read_rate: 1.25
      )
      expect(cost).to be_within(1e-10).of(0.0085)
    end

    it "Claude Opus 4 with cache read+write produces correct cost" do
      mock_client = double("Anthropic::Client")
      mock_messages = double("messages")
      allow(mock_client).to receive(:messages).and_return(mock_messages)
      wrapper = Tokenr::Integrations::Anthropic.wrap(mock_client, agent_id: "test")

      response = anthropic_response(model: "claude-opus-4-6",
                                    input_tokens: 10000, output_tokens: 2000,
                                    cache_creation: 5000, cache_read: 50000)
      allow(mock_messages).to receive(:create).and_return(response)
      wrapper.messages(model: "claude-opus-4-6",
                       messages: [{ role: "user", content: "hi" }])

      body = last_tracked_body
      cost = expected_cost(
        input: body["input_tokens"], output: body["output_tokens"],
        cache_read: body["cache_read_tokens"] || 0,
        cache_write: body["cache_write_tokens"] || 0,
        input_rate: 15.0, output_rate: 75.0,
        cache_read_rate: 1.5, cache_write_rate: 18.75
      )
      expect(cost).to be_within(1e-10).of(0.46875)
    end
  end
end
