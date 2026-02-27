# frozen_string_literal: true

module Tokenr
  module Integrations
    # Wrap an Anthropic client to automatically track costs, including
    # prompt-cache token costs (cache_creation and cache_read).
    #
    # Usage:
    #   require "anthropic"
    #   require "tokenr"
    #
    #   Tokenr.configure { |c| c.api_key = ENV["TOKENR_TOKEN"] }
    #
    #   client  = Anthropic::Client.new(api_key: ENV["ANTHROPIC_API_KEY"])
    #   tracked = Tokenr::Integrations::Anthropic.wrap(client, agent_id: "my-bot")
    #
    #   response = tracked.messages(
    #     model:     "claude-opus-4-5",
    #     max_tokens: 1024,
    #     messages:  [{ role: "user", content: "Hello!" }]
    #   )
    #   # Cost is tracked automatically — no other changes needed.
    #
    module Anthropic
      class << self
        def wrap(client, agent_id: nil, feature_name: nil, tags: {})
          Wrapper.new(client, agent_id: agent_id, feature_name: feature_name, tags: tags)
        end
      end

      class Wrapper
        attr_reader :client, :agent_id, :feature_name, :tags

        def initialize(client, agent_id: nil, feature_name: nil, tags: {})
          @client       = client
          @agent_id     = agent_id
          @feature_name = feature_name
          @tags         = tags
        end

        def messages(model:, messages:, **params)
          start    = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = client.messages.create(model: model, messages: messages, **params)
          latency  = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round

          track_response(response, latency)
          response
        end

        def method_missing(method, *args, **kwargs, &block)
          client.send(method, *args, **kwargs, &block)
        end

        def respond_to_missing?(method, include_private = false)
          client.respond_to?(method, include_private)
        end

        private

        def track_response(response, latency_ms)
          usage = response.usage
          return unless usage

          # Anthropic reports all three token categories separately.
          # input_tokens = non-cached input only (excludes cache hits and writes).
          # cache_creation_input_tokens = tokens written to cache this turn.
          # cache_read_input_tokens = tokens served from cache (billed at ~10% of input rate).
          cache_write = safe_int(usage, :cache_creation_input_tokens)
          cache_read  = safe_int(usage, :cache_read_input_tokens)

          Tokenr.track(
            model:              response.model,
            provider:           "anthropic",
            input_tokens:       usage.input_tokens  || 0,
            output_tokens:      usage.output_tokens || 0,
            cache_write_tokens: cache_write,
            cache_read_tokens:  cache_read,
            latency_ms:         latency_ms,
            agent_id:           agent_id,
            feature_name:       feature_name,
            tags:               tags
          )
        rescue StandardError
          # Never let tracking errors surface to the caller
        end

        def safe_int(usage, method_name)
          return 0 unless usage.respond_to?(method_name)
          (usage.public_send(method_name) || 0).to_i
        end
      end
    end
  end
end
