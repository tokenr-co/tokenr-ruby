# frozen_string_literal: true

require_relative "tokenr/version"
require_relative "tokenr/configuration"
require_relative "tokenr/client"
require_relative "tokenr/tracker"
require_relative "tokenr/integrations/openai"
require_relative "tokenr/integrations/anthropic"

module Tokenr
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class ApiError < Error; end

  class << self
    attr_accessor :configuration

    # Configure the SDK.
    #
    #   Tokenr.configure do |c|
    #     c.api_key   = ENV["TOKENR_TOKEN"]
    #     c.agent_id  = "my-app"
    #   end
    #
    def configure
      self.configuration ||= Configuration.new
      yield(configuration)
    end

    def client
      @client ||= Client.new(configuration)
    end

    def tracker
      @tracker ||= Tracker.new(client)
    end

    # Track a single LLM request.
    def track(model:, input_tokens:, output_tokens:, **options)
      tracker.track(model: model, input_tokens: input_tokens, output_tokens: output_tokens, **options)
    end

    # Track multiple LLM requests in one API call.
    def track_batch(requests)
      tracker.track_batch(requests)
    end

    # Query cost data from the Tokenr API.
    def costs(**options)
      client.get_costs(**options)
    end

    # Reset all module-level state (useful in tests).
    def reset!
      @client = nil
      @tracker = nil
      @configuration = nil
    end
  end
end
