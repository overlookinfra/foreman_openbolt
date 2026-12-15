# frozen_string_literal: true

require 'rake/testtask'

namespace :test do
  Rake::TestTask.new(:rake) do |task|
    task.description = 'Run the tests of the rake task helpers'
    task.test_files = FileList['test/rake/**/*_test.rb']
  end
end
