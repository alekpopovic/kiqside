# frozen_string_literal: true
require 'net/http'
require 'json'
require 'uri'

module Kiqside
  class Client
    def initialize(origin, token = '')
      @base = URI.parse(origin)
      local = @base.scheme == 'http' && %w[localhost 127.0.0.1 ::1].include?(@base.hostname)
      unless (@base.scheme == 'https' || local) && @base.host && ['', '/'].include?(@base.path) &&
             !@base.userinfo && !@base.query && !@base.fragment && !token.match?(/[[:cntrl:] ]/)
        raise ArgumentError, 'Invalid origin or token'
      end
      @token = token
    end

    def health = request('/health', auth: false)
    def metrics = request('/metrics', auth: false)
    def stats = request('/stats')
    def openapi = request('/openapi.json')
    def probe = request('/jobs', post: true)
    def job(id) = request("/jobs/#{segment(id)}")
    def workflow(id) = request("/workflows/#{segment(id)}")
    def signal(id, name) = request("/workflows/#{segment(id)}/signals/#{segment(name)}", post: true)

    private

    def segment(value)
      raise ArgumentError, 'Invalid path segment' if ['', '.', '..'].include?(value) || value.match?(%r{[/\\]})

      URI.encode_www_form_component(value).gsub('+', '%20')
    end

    def request(path, post: false, auth: true)
      raise ArgumentError, 'Missing bearer token' if auth && @token.empty?

      http = Net::HTTP.new(@base.hostname, @base.port, nil)
      http.use_ssl = @base.scheme == 'https'
      http.open_timeout = http.read_timeout = http.write_timeout = 10
      http.max_retries = 0
      req = (post ? Net::HTTP::Post : Net::HTTP::Get).new(path)
      req['X-Kiqside-Client'] = 'api'
      req['Authorization'] = "Bearer #{@token}" if auth
      response = http.request(req)
      raise "Kiqside HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      path == '/metrics' ? response.body : JSON.parse(response.body)
    end
  end
end
