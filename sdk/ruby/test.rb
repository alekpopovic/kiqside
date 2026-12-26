require_relative 'kiqside'
api = Kiqside::Client.new(ARGV.fetch(0), 'fixture')
raise unless api.health['ok'] && api.metrics == 'sample 1'
raise unless api.stats['ok'] && api.openapi['ok'] && api.probe['ok']
raise unless api.job('a b')['ok'] && api.workflow('a b')['ok'] && api.signal('a b', 'go')['ok']
begin
  api.job('..')
  raise 'Bad ID accepted'
rescue ArgumentError
end
