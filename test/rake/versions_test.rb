# frozen_string_literal: true

require 'minitest/autorun'
require 'rake'

Rake.application.init('rake', [])
Rake.application.load_rakefile

class VersionsTest < Minitest::Test
  SPEC_HEADER = <<~SPEC
    # template: foreman_plugin
    %global gem_name foreman-tasks
    %global plugin_name foreman-tasks
    %global foreman_min_version 5.0

    Name: rubygem-foreman-tasks
  SPEC

  SPEC_FOOTER = <<~SPEC
    Release: 1%{?foremandist}%{?dist}
    Summary: Foreman plugin for showing tasks information for resources and users
    License: GPLv3
  SPEC

  GEMSPEC_TEXT = <<~RUBY
    Gem::Specification.new do |s|
      s.name = 'foreman_openbolt'
      s.required_ruby_version = '>= 3.0'

      s.add_dependency 'foreman-tasks', '>= 11.0.0', '< 15'
    end
  RUBY

  def assert_aborts(&block)
    capture_io { assert_raises(SystemExit, &block) }
  end

  def test_active_versions_are_supported_and_rc_releases_in_version_order_with_develop_last
    states = { '5.10' => 'supported', '5.9' => 'supported', '5.11' => 'RC', '5.8' => 'unsupported', '3.0' => nil, 'nightly' => 'nightly' }

    assert_equal ['5.9', '5.10', '5.11', 'develop'], active_foreman_versions(states, '3.17')
  end

  def test_active_versions_leave_out_releases_below_the_minimum
    states = { '3.19' => 'supported', '5.0' => 'supported', 'nightly' => 'nightly' }

    assert_equal ['5.0', 'develop'], active_foreman_versions(states, '5.0')
  end

  def test_active_versions_abort_without_a_supported_release
    assert_aborts { active_foreman_versions({ '5.1' => 'RC', 'nightly' => 'nightly' }, '3.17') }
  end

  def test_requirement_allows_the_minor_series_of_the_packaged_version
    assert_equal '~> 13.12.0', foreman_tasks_requirement("#{SPEC_HEADER}Version: 13.12.4\n#{SPEC_FOOTER}")
  end

  def test_requirement_aborts_without_a_version_line
    assert_aborts { foreman_tasks_requirement(SPEC_HEADER + SPEC_FOOTER) }
  end

  def test_bound_rises_above_a_newest_release_that_reaches_it
    assert_equal GEMSPEC_TEXT.sub("'< 15'", "'< 16'"), raised_foreman_tasks_bound(GEMSPEC_TEXT, Gem::Version.new('15.0.0'))
  end

  def test_bound_stays_when_it_allows_the_newest_release
    assert_nil raised_foreman_tasks_bound(GEMSPEC_TEXT, Gem::Version.new('14.2.0'))
  end

  def test_bound_rises_above_a_newest_release_several_majors_ahead
    assert_equal GEMSPEC_TEXT.sub("'< 15'", "'< 18'"), raised_foreman_tasks_bound(GEMSPEC_TEXT, Gem::Version.new('17.0.0'))
  end

  def test_bound_aborts_without_an_upper_bound
    gemspec = GEMSPEC_TEXT.sub(", '< 15'", '')
    assert_aborts { raised_foreman_tasks_bound(gemspec, Gem::Version.new('15.0.0')) }
  end
end
