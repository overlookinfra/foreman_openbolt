# frozen_string_literal: true

require 'yaml'
require_relative 'rakelib/utils/shell'

FOREMAN_VERSIONS_FILE = 'test/foreman_versions.yml'

def latest_foreman_version
  return @latest_foreman_version if @latest_foreman_version

  result = Shell.capture(
    ['git', 'ls-remote', '--tags', 'https://github.com/theforeman/foreman.git'],
    print_command: false, allowed_exit_codes: [0, 1]
  )
  tags = result.output.scan(%r{refs/tags/([^\s]+)$}).flatten
  versions = tags.filter_map do |tag|
    Gem::Version.new(tag)
  rescue ArgumentError
    nil
  end
  latest = versions.reject(&:prerelease?).max
  @latest_foreman_version = latest ? "#{latest.segments[0]}.#{latest.segments[1]}" : '5.0'
end

# The latest release is looked up only when a task asks for the version and FOREMAN_VERSION is not set.
def selected_foreman_version
  ENV.fetch('FOREMAN_VERSION') { latest_foreman_version }
end

def minimum_supported_foreman_version
  engine_path = File.join(__dir__, 'lib', 'foreman_openbolt', 'engine.rb')
  content = File.read(engine_path)
  match = content.match(/requires_foreman\s+['"]>= (\d+\.\d+)/)
  abort 'Could not parse minimum Foreman version from engine.rb'.red unless match
  match[1]
end

def supported_foreman_releases
  min = Gem::Version.new(minimum_supported_foreman_version)
  max = Gem::Version.new(latest_foreman_version)

  result = Shell.capture(
    ['git', 'ls-remote', '--tags', 'https://github.com/theforeman/foreman.git'],
    print_command: false, allowed_exit_codes: [0, 1]
  )
  tags = result.output.scan(%r{refs/tags/([^\s]+)$}).flatten
  versions = tags.filter_map do |tag|
    Gem::Version.new(tag)
  rescue ArgumentError
    nil
  end

  versions.reject(&:prerelease?)
          .map { |v| "#{v.segments[0]}.#{v.segments[1]}" }
          .uniq
          .map { |v| Gem::Version.new(v) }
          .grep(min..max)
          .sort
          .map(&:to_s)
end

def tested_foreman_versions
  YAML.load_file(FOREMAN_VERSIONS_FILE)
end

# Foreman publishes the packages of its develop branch as the nightly release.
def foreman_package_release(foreman_version)
  foreman_version == 'develop' ? 'nightly' : foreman_version
end

task default: :lint
