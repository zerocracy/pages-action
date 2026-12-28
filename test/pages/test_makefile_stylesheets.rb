# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../test__helper'

class TestMakefileStylesheets < Minitest::Test
  def test_drops_removed_stylesheets_from_incremental_builds
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(__dir__, '../../Makefile'), dir)
      Dir.mkdir(File.join(dir, 'xsl'))
      File.write(File.join(dir, 'xsl/vitals.xsl'), 'current')
      helper = File.join(dir, 'xsl/helper.xsl')
      File.write(helper, 'old')
      assets(dir)
      cached = File.join(dir, 'target/xsl/helper.xsl')
      assert_path_exists(cached)
      File.unlink(helper)
      other = File.join(dir, 'target/xsl/notes.txt')
      File.write(other, 'keep')
      assets(dir)
      refute_path_exists(cached)
      assert_equal('current', File.read(File.join(dir, 'target/xsl/vitals.xsl')))
      assert_equal('keep', File.read(other))
    end
  end

  private

  def assets(dir)
    args = %w[make -j2 -o target/js/main.js -o target/css/main.css assets]
    out, status = Open3.capture2e(*args, chdir: dir)
    assert_predicate(status, :success?, out)
  end
end
