# frozen_string_literal: true

require "net/http"
require "json"
require "openssl"
require "uri"

module Tokenr
  class Client
    attr_reader :config

    def initialize(config)
      @config = config
    end

    def track(data)
      config.validate!
      post("/api/v1/track", data)
    end

    def track_batch(requests)
      config.validate!
      post("/api/v1/track/batch", { requests: requests })
    end

    def get_costs(start_date: nil, end_date: nil, agent_id: nil, model: nil, group_by: nil)
      config.validate!
      params = {}
      params[:start_date] = start_date if start_date
      params[:end_date]   = end_date   if end_date
      params[:agent_id]   = agent_id   if agent_id
      params[:model]      = model      if model
      params[:group_by]   = group_by   if group_by
      get("/api/v1/costs", params)
    end

    def get_costs_by_agent(limit: 50)
      config.validate!
      get("/api/v1/costs/agents", { limit: limit })
    end

    def get_costs_by_model
      config.validate!
      get("/api/v1/costs/models")
    end

    def get_timeseries(interval: "day", **filters)
      config.validate!
      get("/api/v1/costs/timeseries", filters.merge(interval: interval))
    end

    def token_info
      config.validate!
      get("/api/v1/tokens/me")
    end

    private

    def post(path, body)
      request(:post, path, body)
    end

    def get(path, params = {})
      request(:get, path, nil, params)
    end

    def request(method, path, body = nil, params = {})
      uri  = build_uri(path, params)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl      = uri.scheme == "https"
      http.open_timeout = 5
      http.read_timeout = 30
      if http.use_ssl?
        # Use VERIFY_PEER with an explicit cert store that has no CRL check flags.
        # This keeps certificate chain validation while avoiding CRL fetch failures
        # on servers whose CA certificates have CRL distribution points that are
        # unreachable or return errors.
        http.verify_mode = OpenSSL::SSL::VERIFY_PEER
        http.cert_store  = OpenSSL::X509::Store.new.tap(&:set_default_paths)
      end

      req = build_request(method, uri, body)
      handle_response(http.request(req))
    end

    def build_uri(path, params = {})
      uri = URI.join(config.api_base, path)
      uri.query = URI.encode_www_form(params) if params.any?
      uri
    end

    def build_request(method, uri, body)
      req = case method
            when :post then Net::HTTP::Post.new(uri)
            when :get  then Net::HTTP::Get.new(uri)
            else raise ArgumentError, "Unsupported HTTP method: #{method}"
            end

      req["Authorization"] = "Bearer #{config.api_key}"
      req["Content-Type"]  = "application/json"
      req["User-Agent"]    = "tokenr-ruby/#{VERSION}"
      req.body = body.to_json if body
      req
    end

    def handle_response(response)
      case response.code.to_i
      when 200..299
        JSON.parse(response.body, symbolize_names: true)
      when 401
        raise ApiError, "Unauthorized: invalid API key"
      when 403
        raise ApiError, "Forbidden: insufficient token permissions"
      when 422
        data = JSON.parse(response.body, symbolize_names: true)
        raise ApiError, "Validation error: #{data[:error]}"
      else
        raise ApiError, "API error (#{response.code}): #{response.body}"
      end
    end
  end
end
