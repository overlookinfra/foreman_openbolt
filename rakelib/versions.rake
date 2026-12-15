# frozen_string_literal: true

require 'json'

namespace :versions do
  desc 'Print the Foreman versions of the unit and acceptance test matrices'
  task :matrix do
    unit_versions = tested_foreman_versions.keys
    # The acceptance suite installs Foreman from the packages of a release, which develop does not have.
    acceptance_versions = unit_versions - ['develop']
    outputs = "unit=#{unit_versions.to_json}\nacceptance=#{acceptance_versions.to_json}\n"
    puts outputs
    File.write(ENV['GITHUB_OUTPUT'], outputs, mode: 'a') if ENV['GITHUB_OUTPUT']
  end
end
