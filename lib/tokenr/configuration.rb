# frozen_string_literal: true

module Tokenr
  class Configuration
    attr_accessor :api_key, :api_base, :agent_id, :team_id, :default_tags,
                  :async, :batch_size, :flush_interval

    def initialize
      @api_key        = ENV["TOKENR_TOKEN"]
      @api_base       = ENV["TOKENR_API_BASE"] || "https://tokenr.co"
      @agent_id       = nil
      @team_id        = nil
      @default_tags   = {}
      @async          = true
      @batch_size     = 100
      @flush_interval = 5
    end

    def valid?
      !api_key.nil? && !api_key.empty?
    end

    def validate!
      raise ConfigurationError, "API key is required. Set TOKENR_TOKEN or pass api_key to Tokenr.configure." unless valid?
    end
  end
end
