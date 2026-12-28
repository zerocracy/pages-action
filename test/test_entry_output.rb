# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'English'
require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'test__helper'

class TestEntryOutput < Minitest::Test
  def test_resolves_relative_action_and_workspace_directories_from_the_invocation_directory
    Dir.mktmpdir do |dir|
      action = File.join(dir, 'action tree')
      workspace = File.join(dir, 'input')
      shadow = File.join(dir, 'shadow')
      FileUtils.mkdir_p([action, workspace, File.join(shadow, 'action tree', 'judges')])
      FileUtils.mkdir_p(File.join(shadow, 'input'))
      File.write(File.join(workspace, 'sample.fb'), '')
      File.write(File.join(shadow, 'input/sample.fb'), '')
      FileUtils.cp(File.join(__dir__, '..', 'entry.sh'), action, preserve: true)
      probe = File.join(dir, 'judges')
      File.write(probe, <<~SH)
        #!/usr/bin/env bash
        if [ "$1" = --version ]; then exit 0; fi
        if [ "$1" = update ]; then
          test "${@: -2:1}" -ef "$EXPECTED_JUDGES" || { echo missing-judges-directory; exit 20; }
          echo found-judges-directory
          exit 19
        fi
      SH
      FileUtils.mkdir_p(File.join(action, 'judges'))
      File.chmod(0o755, probe)
      [
        ['.', workspace, ['./action tree/entry.sh', 'action tree']],
        [shadow, workspace, ['./action tree/entry.sh', 'action tree']],
        [shadow, workspace, ['action tree/entry.sh']],
        [shadow, 'input', ['./action tree/entry.sh', action]]
      ].each do |cdpath, input, (program, *args)|
        out, status = Open3.capture2e(
          {
            'JUDGES' => probe, 'LATEST_VERSION' => 'fixture', 'GITHUB_WORKSPACE' => input,
            'INPUT_FACTBASE' => 'sample.fb', 'INPUT_OUTPUT' => 'output', 'CDPATH' => cdpath,
            'EXPECTED_JUDGES' => File.join(action, 'judges')
          },
          [program, program], *args, chdir: dir
        )
        assert_equal(19, status.exitstatus, out)
        assert_includes(out, 'found-judges-directory')
        refute_path_exists(File.join(shadow, 'input/output'))
      end
    end
  end

  def test_creates_an_output_directory_that_starts_with_a_hyphen
    script = File.read(File.join(__dir__, '..', 'entry.sh'))[
      /^if \[ -z "\$\{INPUT_OUTPUT\}" \]; then\n(?:.*\n)*?staging=.*\n/
    ]
    refute_nil(script, 'No output directory setup found in entry.sh')
    Dir.mktmpdir do |dir|
      out = IO.popen(
        { 'INPUT_OUTPUT' => '-generated-pages' },
        ['bash', '-e', '-c', "#{script}\necho \"${staging}\"; test -d \"${INPUT_OUTPUT}\""],
        chdir: dir, err: %i[child out], &:read
      )
      assert_predicate($CHILD_STATUS, :success?, out)
      assert_path_exists(File.join(dir, '-generated-pages'), out)
      assert_includes(out, '-generated-pages/.pages-action.', out)
    end
  end
end
