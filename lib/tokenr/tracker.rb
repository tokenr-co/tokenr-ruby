# frozen_string_literal: true

module Tokenr
  class Tracker
    attr_reader :client, :queue

    def initialize(client)
      @client  = client
      @queue   = []
      @mutex   = Mutex.new
      @flusher = nil
      start_flusher if client.config.async
    end

    def track(model:, input_tokens:, output_tokens:, cache_read_tokens: 0, cache_write_tokens: 0, **options)
      data = build_request(model, input_tokens, output_tokens, options.merge(cache_read_tokens: cache_read_tokens, cache_write_tokens: cache_write_tokens))

      if client.config.async
        enqueue(data)
      else
        client.track(data)
      end
    end

    def track_batch(requests)
      formatted = requests.map do |r|
        build_request(r[:model], r[:input_tokens], r[:output_tokens], r)
      end

      if client.config.async
        formatted.each { |r| enqueue(r) }
      else
        client.track_batch(formatted)
      end
    end

    def flush
      to_send = nil
      @mutex.synchronize do
        return if @queue.empty?
        to_send = @queue.dup
        @queue.clear
      end

      to_send.each_slice(client.config.batch_size) do |batch|
        client.track_batch(batch)
      rescue StandardError => e
        warn "[Tokenr] Flush error: #{e.message}"
      end
    end

    def shutdown
      @flusher&.kill
      flush
    end

    private

    def build_request(model, input_tokens, output_tokens, options)
      config = client.config
      cache_read  = options[:cache_read_tokens].to_i
      cache_write = options[:cache_write_tokens].to_i
      {
        model:              model,
        input_tokens:       input_tokens,
        output_tokens:      output_tokens,
        cache_read_tokens:  cache_read  > 0 ? cache_read  : nil,
        cache_write_tokens: cache_write > 0 ? cache_write : nil,
        agent_id:           options[:agent_id]     || config.agent_id,
        team_id:            options[:team_id]      || config.team_id,
        feature_name:       options[:feature_name],
        provider:           options[:provider],
        latency_ms:         options[:latency_ms],
        status:             options[:status]       || "success",
        external_id:        options[:external_id],
        total_cost:         options[:total_cost],
        requested_at:       options[:requested_at] || Time.now.iso8601,
        tags:               config.default_tags.merge(options[:tags] || {}),
        metrics:            options[:metrics]
      }.compact
    end

    def enqueue(data)
      @mutex.synchronize { @queue << data }
      flush if @queue.size >= client.config.batch_size
    end

    def start_flusher
      interval = client.config.flush_interval
      @flusher = Thread.new do
        loop do
          sleep interval
          flush
        end
      end
      @flusher.abort_on_exception = false
      at_exit { shutdown }
    end
  end
end
