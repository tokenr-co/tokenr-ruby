# frozen_string_literal: true

module Tokenr
  module Integrations
    # Wrap an OpenAI client to automatically track costs.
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
    module OpenAI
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

        def chat(parameters:)
          timed { client.chat(parameters: parameters) } do |response, latency_ms|
            track_chat_response(parameters[:model], response, latency_ms)
          end
        end

        def completions(parameters:)
          timed { client.completions(parameters: parameters) } do |response, latency_ms|
            track_chat_response(parameters[:model], response, latency_ms)
          end
        end

        def embeddings(parameters:)
          timed { client.embeddings(parameters: parameters) } do |response, latency_ms|
            usage = response.dig("usage")
            next unless usage

            Tokenr.track(
              model:        parameters[:model],
              provider:     "openai",
              input_tokens: usage["prompt_tokens"] || 0,
              output_tokens: 0,
              latency_ms:   latency_ms,
              agent_id:     agent_id,
              feature_name: feature_name,
              tags:         tags
            )
          end
        end

        # Pass any other methods straight through to the underlying client.
        def method_missing(method, *args, **kwargs, &block)
          client.send(method, *args, **kwargs, &block)
        end

        def respond_to_missing?(method, include_private = false)
          client.respond_to?(method, include_private)
        end

        private

        def timed
          start    = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = yield
          latency  = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round
          yield response, latency if block_given?
          response
        end

        def track_chat_response(model, response, latency_ms)
          usage = response.dig("usage")
          return unless usage

          Tokenr.track(
            model:         model,
            provider:      "openai",
            input_tokens:  usage["prompt_tokens"]     || 0,
            output_tokens: usage["completion_tokens"] || 0,
            latency_ms:    latency_ms,
            agent_id:      agent_id,
            feature_name:  feature_name,
            tags:          tags
          )
        end
      end
    end
  end
end
