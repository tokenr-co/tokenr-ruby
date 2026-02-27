# frozen_string_literal: true

module Tokenr
  module Integrations
    # Wrap an OpenAI client (or any OpenAI-compatible client) to automatically
    # track costs, including prompt-cache token costs.
    #
    # Usage:
    #   require "openai"
    #   require "tokenr"
    #
    #   Tokenr.configure { |c| c.api_key = ENV["TOKENR_TOKEN"] }
    #
    #   client = OpenAI::Client.new(access_token: ENV["OPENAI_API_KEY"])
    #   tracked = Tokenr::Integrations::OpenAI.wrap(client, agent_id: "my-bot")
    #
    #   response = tracked.chat(parameters: { model: "gpt-4o", messages: [...] })
    #   # Cost is tracked automatically — no other changes needed.
    #
    #   # For OpenAI-compatible providers (MiniMax, DeepSeek, etc.) the provider
    #   # is auto-detected from the client's URI base. Pass provider: explicitly
    #   # to override if needed.
    #   minimax_client = OpenAI::Client.new(
    #     access_token: ENV["MINIMAX_API_KEY"],
    #     uri_base: "https://api.minimax.io/v1/"
    #   )
    #   tracked = Tokenr::Integrations::OpenAI.wrap(minimax_client, agent_id: "my-bot")
    #
    module OpenAI
      # Maps URI base substrings to Tokenr provider slugs.
      PROVIDER_MAP = {
        "minimax"    => "minimax",
        "anthropic"  => "anthropic",
        "googleapis" => "google",
        "mistral"    => "mistral",
        "cohere"     => "cohere",
        "deepseek"   => "deepseek",
        "x.ai"       => "xai",
        "xai"        => "xai",
        "azure"      => "azure_openai",
      }.freeze

      class << self
        def wrap(client, agent_id: nil, feature_name: nil, tags: {}, provider: nil)
          Wrapper.new(client, agent_id: agent_id, feature_name: feature_name, tags: tags, provider: provider)
        end
      end

      class Wrapper
        attr_reader :client, :agent_id, :feature_name, :tags

        def initialize(client, agent_id: nil, feature_name: nil, tags: {}, provider: nil)
          @client           = client
          @agent_id         = agent_id
          @feature_name     = feature_name
          @tags             = tags
          @explicit_provider = provider
        end

        def chat(parameters:)
          start    = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = client.chat(parameters: parameters)
          latency  = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round
          track_chat_response(response, latency)
          response
        end

        def completions(parameters:)
          start    = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = client.completions(parameters: parameters)
          latency  = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round
          track_chat_response(response, latency)
          response
        end

        def embeddings(parameters:)
          start    = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = client.embeddings(parameters: parameters)
          latency  = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round
          usage    = response.dig("usage")
          if usage
            Tokenr.track(
              model:         response.dig("model") || parameters[:model],
              provider:      provider,
              input_tokens:  usage["prompt_tokens"] || 0,
              output_tokens: 0,
              latency_ms:    latency,
              agent_id:      agent_id,
              feature_name:  feature_name,
              tags:          tags
            )
          end
          response
        end

        # Pass any other methods straight through to the underlying client.
        def method_missing(method, *args, **kwargs, &block)
          client.send(method, *args, **kwargs, &block)
        end

        def respond_to_missing?(method, include_private = false)
          client.respond_to?(method, include_private)
        end

        private

        def provider
          return @explicit_provider if @explicit_provider

          # Try to read the URI base from the wrapped client so we can
          # identify OpenAI-compatible providers automatically.
          uri = [:@uri_base, :@api_base, :@base_url].reduce("") do |acc, ivar|
            acc.empty? ? client.instance_variable_get(ivar).to_s : acc
          end.downcase

          PROVIDER_MAP.each { |keyword, slug| return slug if uri.include?(keyword) }
          "openai"
        end

        def track_chat_response(response, latency_ms)
          usage = response.dig("usage")
          return unless usage

          # prompt_tokens_details.cached_tokens = tokens served from cache.
          # These are included in prompt_tokens, billed at a lower rate.
          details   = response.dig("usage", "prompt_tokens_details") || {}
          cache_read = (details["cached_tokens"] || 0).to_i
          non_cached_input = [(usage["prompt_tokens"] || 0).to_i - cache_read, 0].max

          Tokenr.track(
            model:             response.dig("model"),
            provider:          provider,
            input_tokens:      non_cached_input,
            output_tokens:     (usage["completion_tokens"] || 0).to_i,
            cache_read_tokens: cache_read,
            latency_ms:        latency_ms,
            agent_id:          agent_id,
            feature_name:      feature_name,
            tags:              tags
          )
        end
      end
    end
  end
end
