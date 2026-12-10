#!/usr/bin/env ruby
# Adds one go dependency to manifest.yml and drops older patch versions of the same
# line for the same stack (removal_strategy remove_all in buildpacks-ci).
# Rewrites the file with Ruby's YAML emitter, which is what the Concourse pipeline used,
# so the diff stays limited to the changed entries.
require 'date'
require 'optparse'
require 'yaml'

opts = {}
parser = OptionParser.new do |o|
  %w[version stack uri sha256 source-url source-sha256 line deprecation-date deprecation-link].each do |key|
    o.on("--#{key} VALUE") { |v| opts[key] = v }
  end
end
parser.parse!

path = File.expand_path('../manifest.yml', __dir__)
manifest = YAML.load_file(path, permitted_classes: [Date, Time])

version = opts.fetch('version')
stack = opts.fetch('stack')
minor = ->(v) { v.to_s.split('.')[0, 2].join('.') }
key = ->(v) { v.to_s.split('.').map(&:to_i) }

new_dep = {
  'name' => 'go',
  'version' => version,
  'uri' => opts.fetch('uri'),
  'sha256' => opts.fetch('sha256'),
  'cf_stacks' => [stack],
  'source' => opts.fetch('source-url'),
  'source_sha256' => opts.fetch('source-sha256')
}

deps = manifest['dependencies']
same = deps.select do |d|
  d['name'] == 'go' && minor[d['version']] == minor[version] && d['cf_stacks'] == [stack]
end

if same.any? { |d| (key[d['version']] <=> key[version]) == 1 }
  puts "newer go #{minor[version]}.x already present for #{stack}, nothing to do"
else
  deps = (deps - same) + [new_dep]
  manifest['dependencies'] = deps.each_with_index
                                 .sort_by { |d, i| [d['name'], key[d['version']], d['cf_stacks'], i] }
                                 .map(&:first)
end

date = opts['deprecation-date'].to_s
link = opts['deprecation-link'].to_s
unless date.empty? || link.empty?
  line = opts.fetch('line').downcase
  dates = manifest.fetch('dependency_deprecation_dates', [])
                  .reject { |d| d['version_line'] == line && d['name'] == 'go' }
  dates << { 'version_line' => line, 'name' => 'go', 'date' => Date.parse(date), 'link' => link }
  manifest['dependency_deprecation_dates'] = dates.sort_by { |d| [d['name'], d['version_line']] }
end

File.write(path, manifest.to_yaml)
