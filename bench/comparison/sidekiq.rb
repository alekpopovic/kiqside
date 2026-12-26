gem 'sidekiq', '7.3.10'
require 'sidekiq'
require 'json'
class SampleJob
  include Sidekiq::Job
  sidekiq_options retry: false
  RESULTS = Queue.new
  def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :microsecond)
  def perform(id, at)
    RESULTS << [id, SampleJob.now - at]
  end
end

Sidekiq.configure_server do |config|
  config.redis = {url: ENV.fetch('REDIS_URL')}
  config.logger.level = Logger::WARN
  config.on(:startup) do
    Thread.new do
      sleep 1
      n = 5000
      start = SampleJob.now
      (1..n).each_slice(250) do |chunk|
        SampleJob.perform_bulk(chunk.map { |id| [id, SampleJob.now] })
      end
      ids, waits = Array.new(n) { SampleJob::RESULTS.pop }.transpose
      raise 'Missing or duplicate work' unless ids.sort == (1..n).to_a
      total = SampleJob.now - start
      puts JSON.generate(engine: 'Sidekiq', jobs: n, jobs_per_second: (n*1_000_000.0/total).round, p95_us: waits.sort[4749])
      Process.kill('TERM', Process.pid)
    end
  end
end
