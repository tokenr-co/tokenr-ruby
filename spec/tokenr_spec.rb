# frozen_string_literal: true

require "spec_helper"

RSpec.describe Tokenr do
  let(:api_url) { "https://tokenr.co/api/v1/track" }

  before do
    Tokenr.configure do |c|
      c.api_key = "test-token-abc"
      c.async   = false  # synchronous for predictable test behaviour
    end
  end

  describe ".configure" do
    it "sets api_key from block" do
      expect(Tokenr.configuration.api_key).to eq("test-token-abc")
    end

    it "reads TOKENR_TOKEN from the environment" do
      Tokenr.reset!
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("TOKENR_TOKEN").and_return("env-token-xyz")

      Tokenr.configure { |_c| }  # no explicit api_key
      expect(Tokenr.configuration.api_key).to eq("env-token-xyz")
    end

    it "defaults api_base to tokenr.co" do
      expect(Tokenr.configuration.api_base).to eq("https://tokenr.co")
    end

    it "allows overriding api_base" do
      Tokenr.configure { |c| c.api_base = "https://self-hosted.example.com" }
      expect(Tokenr.configuration.api_base).to eq("https://self-hosted.example.com")
    end
  end

  describe ".track" do
    it "POSTs to the track endpoint with required fields" do
      stub = stub_request(:post, api_url)
        .to_return(status: 200, body: '{"id":"req_1"}', headers: { "Content-Type" => "application/json" })

      Tokenr.track(provider: "openai", model: "gpt-4o", input_tokens: 100, output_tokens: 50)

      expect(stub).to have_been_requested
      body = JSON.parse(WebMock::RequestRegistry.instance.requested_signatures.last.body)
      expect(body["model"]).to eq("gpt-4o")
      expect(body["input_tokens"]).to eq(100)
      expect(body["output_tokens"]).to eq(50)
    end

    it "sends Bearer auth header" do
      stub = stub_request(:post, api_url)
        .with(headers: { "Authorization" => "Bearer test-token-abc" })
        .to_return(status: 200, body: "{}")

      Tokenr.track(provider: "openai", model: "gpt-4o", input_tokens: 10, output_tokens: 5)

      expect(stub).to have_been_requested
    end

    it "merges default_tags with per-call tags" do
      Tokenr.configure { |c| c.default_tags = { environment: "test" } }

      stub = stub_request(:post, api_url).to_return(status: 200, body: "{}")

      Tokenr.track(
        provider:      "openai",
        model:         "gpt-4o",
        input_tokens:  10,
        output_tokens: 5,
        tags:          { feature: "chat" }
      )

      body = JSON.parse(WebMock::RequestRegistry.instance.requested_signatures.last.body)
      expect(body["tags"]).to include("environment" => "test", "feature" => "chat")
    end

    it "uses default agent_id when none supplied per-call" do
      Tokenr.configure { |c| c.agent_id = "default-agent" }
      stub = stub_request(:post, api_url).to_return(status: 200, body: "{}")

      Tokenr.track(provider: "openai", model: "gpt-4o", input_tokens: 10, output_tokens: 5)

      body = JSON.parse(WebMock::RequestRegistry.instance.requested_signatures.last.body)
      expect(body["agent_id"]).to eq("default-agent")
    end
  end

  describe Tokenr::Configuration do
    it "raises ConfigurationError when api_key is blank" do
      Tokenr.reset!
      Tokenr.configure { |c| c.api_key = nil }
      expect { Tokenr.configuration.validate! }.to raise_error(Tokenr::ConfigurationError)
    end
  end

  describe ".reset!" do
    it "clears client and tracker singletons" do
      _c = Tokenr.client
      _t = Tokenr.tracker
      Tokenr.reset!
      # After reset, new instances are created
      expect(Tokenr.instance_variable_get(:@client)).to be_nil
      expect(Tokenr.instance_variable_get(:@tracker)).to be_nil
    end
  end
end
