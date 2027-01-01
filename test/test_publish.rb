# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestPublish < Minitest::Test
  def test_preserves_both_kinds_of_html_when_a_second_product_claims_the_same_path
    %w[foo foo-vitals].permutation.each do |first, second|
      Dir.mktmpdir do |output|
        message, status = publish(output, first, 'initial')
        assert_predicate(status, :success?, message)
        before = files(output)
        message, status = publish(output, second, 'different')
        refute_predicate(status, :success?, message)
        assert_includes(message, File.join(output, 'foo-vitals.html'))
        assert_equal(before, files(output))
        message, status = publish(output, first, 'updated')
        assert_predicate(status, :success?, message)
        assert_equal('updated', File.read(File.join(output, 'foo-vitals.html')))
      end
    end
  end

  def test_publishes_only_the_six_report_files_when_judges_also_writes_cache_keys
    Dir.mktmpdir do |output|
      existing = File.join(output, 'foo.xml.judges-options')
      File.write(existing, 'previous')
      message, status =
        publish(output, 'foo', 'updated') do |staging|
          %w[foo.xml.judges-options foo.rich.xml.judges-options].each do |key|
            File.write(File.join(staging, key), 'cache')
          end
        end
      assert_predicate(status, :success?, message)
      assert_equal('previous', File.read(existing))
      refute_path_exists(File.join(output, 'foo.rich.xml.judges-options'))
      %w[.html -vitals.html -badge.svg .xml .json .yaml].each do |suffix|
        assert_equal('updated', File.read(File.join(output, "foo#{suffix}")))
      end
    end
  end

  def test_checks_ownership_in_a_sticky_output_directory_before_publishing
    skip('Sticky directories require POSIX file permissions') if File::ALT_SEPARATOR
    Dir.mktmpdir do |output|
      File.chmod(0o1700, output)
      File.write(File.join(output, 'foo.xml'), 'previous')
      publisher = 'def Process.euid = Process.uid + 1; load ARGV.shift'
      message, status = publish(output, 'foo', 'updated', '-e', publisher)
      refute_predicate(status, :success?, message)
      assert_includes(message, File.join(output, 'foo.xml'))
      assert_equal({ 'foo.xml' => 'previous' }, files(output))
      message, status = publish(output, 'foo', 'updated')
      assert_predicate(status, :success?, message)
      assert_equal('updated', File.read(File.join(output, 'foo.xml')))
    end
  end

  def test_republishes_a_product_two_suffixes_away_from_another
    Dir.mktmpdir do |output|
      message, status = publish(output, 'foo', 'base')
      assert_predicate(status, :success?, message)
      base = files(output)
      message, status = publish(output, 'foo-vitals-vitals', 'old')
      assert_predicate(status, :success?, message)
      message, status = publish(output, 'foo-vitals-vitals', 'new')
      assert_predicate(status, :success?, message)
      current = files(output)
      assert_equal(base, current.slice(*base.keys))
      assert_equal('new', current.fetch('foo-vitals-vitals.html'))
      assert_equal('new', current.fetch('foo-vitals-vitals-vitals.html'))
    end
  end

  def test_recognizes_the_immediate_owner_of_a_repeated_suffix
    Dir.mktmpdir do |output|
      owner = 'foo-vitals'
      other = 'foo-vitals-vitals'
      message, status = publish(output, owner, 'original')
      assert_predicate(status, :success?, message)
      before = files(output)
      message, status = publish(output, other, 'replacement')
      refute_predicate(status, :success?, message)
      assert_includes(message, File.join(output, 'foo-vitals-vitals.html'))
      assert_includes(message, owner.inspect)
      assert_equal(before, files(output))
    end
  end

  def test_checks_for_directories_before_replacing_existing_files
    Dir.mktmpdir do |output|
      html = File.join(output, 'foo.html')
      File.write(html, 'previous')
      Dir.mkdir(File.join(output, 'foo.xml'))
      message, status = publish(output, 'foo', 'updated')
      refute_predicate(status, :success?, message)
      assert_includes(message, 'Cannot replace a directory')
      assert_equal('previous', File.read(html))
      assert_equal(%w[foo.html foo.xml], Dir.glob('*', base: output))
    end
  end

  private

  def publish(output, name, content, *options)
    Dir.mktmpdir do |staging|
      %w[.html -vitals.html -badge.svg .xml .json .yaml].each do |suffix|
        File.write(File.join(staging, "#{name}#{suffix}"), content)
      end
      yield(staging) if block_given?
      Open3.capture2e(RbConfig.ruby, *options, File.expand_path('../makes/publish.rb', __dir__), staging, output, name)
    end
  end

  def files(output)
    Dir.children(output).to_h { |name| [name, File.binread(File.join(output, name))] }
  end
end
