# frozen_string_literal: true

require File.expand_path('lib/foreman_openbolt/version', __dir__)

Gem::Specification.new do |s|
  s.name        = 'foreman_openbolt'
  s.version     = ForemanOpenbolt::VERSION
  s.metadata    = { 'is_foreman_plugin' => 'true',
'rubygems_mfa_required' => 'true' }
  s.license     = 'GPL-3.0-only'
  s.authors     = ['Overlook InfraTech']
  s.email       = ['contact@overlookinfratech.com']
  s.homepage    = 'https://github.com/overlookinfra/foreman_openbolt'
  s.summary     = 'Foreman OpenBolt integration'
  # also update locale/gemspec.rb
  s.description = 'This plugin adds OpenBolt integration into Foreman, ' \
                  'allowing users to run tasks and plans present in their environment.'

  # An acceptance run generates SSH keys in the fixtures, and they stay out of the gem.
  s.files = Dir['{app,config,db,lib,locale,test,webpack}/**/*'].reject { |path| path.start_with?('test/acceptance/fixtures/keys/') } +
            ['LICENSE', 'Rakefile', 'README.md', 'package.json']

  s.required_ruby_version = '>= 3.0'

  s.add_dependency 'foreman-tasks', '>= 11.0.0', '< 15'
end
