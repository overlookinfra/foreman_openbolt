# frozen_string_literal: true

require 'json'
require 'tmpdir'
require_relative 'utils/shell'

def active_foreman_versions(states, minimum_version)
  abort 'No release in web/releases of foreman-documentation has the state "supported", so its layout has changed.'.red unless states.value?('supported')

  minimum = Gem::Version.new(minimum_version)
  releases = states.filter_map { |version, state| Gem::Version.new(version) if ['supported', 'RC'].include?(state) }
  releases = releases.select { |version| version >= minimum }.sort.map(&:to_s)
  states.value?('nightly') ? releases + ['develop'] : releases
end

def foreman_tasks_requirement(spec)
  match = spec.match(/^Version:\s*(\d+)\.(\d+)\./)
  abort 'Could not find the Version line in the foreman-tasks spec of foreman-packaging'.red unless match
  "~> #{match[1]}.#{match[2]}.0"
end

def raised_foreman_tasks_bound(gemspec, latest_release)
  match = gemspec.match(/^(\s*s\.add_dependency 'foreman-tasks', .*'< )(\d+)'$/)
  abort "Could not find the upper bound of the foreman-tasks dependency in #{GEMSPEC}".red unless match
  major = latest_release.segments.first
  return if major < match[2].to_i

  gemspec.sub(match[0], "#{match[1]}#{major + 1}'")
end

namespace :versions do
  desc 'Print the Foreman versions of the unit and acceptance test matrices'
  task :matrix do
    unit_versions = tested_foreman_versions.keys
    # develop stays out of the acceptance tests until the plugin UI works with PatternFly 6
    # and the package builds run on EL 10. Remove the exclusion to add its cell.
    acceptance_versions = unit_versions - ['develop']
    outputs = "unit=#{unit_versions.to_json}\nacceptance=#{acceptance_versions.to_json}\n"
    puts outputs
    File.write(ENV['GITHUB_OUTPUT'], outputs, mode: 'a') if ENV['GITHUB_OUTPUT']
  end

  desc "Update #{FOREMAN_VERSIONS_FILE} and the foreman-tasks bound in the gemspec"
  task :update do
    states = Dir.mktmpdir do |dir|
      puts 'Cloning foreman-documentation...'.magenta
      Shell.run(['git', 'clone', '--depth', '1', 'https://github.com/theforeman/foreman-documentation.git', dir])
      Dir.glob(File.join(dir, 'web', 'releases', '*.json')).to_h do |path|
        [File.basename(path, '.json'), JSON.parse(File.read(path))['state']]
      end
    end
    versions = active_foreman_versions(states, minimum_supported_foreman_version)
    puts "Active Foreman versions: #{versions.join(', ')}".magenta

    requirements = versions.to_h do |version|
      next [version, nil] if version == 'develop'

      spec_path = File.join(foreman_packaging_path(version),
        'packages', 'plugins', 'rubygem-foreman-tasks', 'rubygem-foreman-tasks.spec')
      [version, foreman_tasks_requirement(File.read(spec_path))]
    end
    puts "Packaged foreman-tasks series: #{requirements.compact}".magenta

    current_content = File.read(FOREMAN_VERSIONS_FILE)
    header = current_content[/\A(?:#.*\n)*/]
    content = header + YAML.dump(requirements)
    if current_content == content
      puts "#{FOREMAN_VERSIONS_FILE} is up to date".green
    else
      File.write(FOREMAN_VERSIONS_FILE, content)
      puts "Updated #{FOREMAN_VERSIONS_FILE}".green
    end

    latest_release = Gem.latest_version_for('foreman-tasks')
    abort 'Could not look up the newest foreman-tasks release on RubyGems.org'.red unless latest_release
    puts "Newest foreman-tasks release: #{latest_release}".magenta
    gemspec = raised_foreman_tasks_bound(File.read(GEMSPEC), latest_release)
    if gemspec
      File.write(GEMSPEC, gemspec)
      puts "Raised the foreman-tasks bound in #{GEMSPEC} to allow #{latest_release}".green
    else
      puts "The foreman-tasks bound in #{GEMSPEC} already allows #{latest_release}".green
    end
  end
end
