# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

staging, output, name = ARGV
path, mode = File::ALT_SEPARATOR ? [File.join(output, '.pages-action.lock'), 'a'] : [output, 'r']
File.open(path, mode) do |lock|
  lock.flock(File::LOCK_EX)
  pairs = [[name, "#{name}-vitals"]]
  pairs << [name.delete_suffix('-vitals'), name] if name.end_with?('-vitals')
  extensions = %w[html json]
  pairs.each do |short, long|
    other = name == short ? long : short
    next unless File.file?(File.join(output, "#{other}-badge.svg"))
    extensions.each do |ext|
      shared = File.join(output, "#{long}.#{ext}")
      next unless File.file?(shared)
      abort("Cannot publish #{name.inspect}: #{shared} belongs to #{other.inspect}. Use a separate output directory.")
    end
  end
  files = Dir.glob('*', base: staging).select { |file| File.file?(File.join(staging, file)) }
  blocked = files.find { |file| File.directory?(File.join(output, file)) }
  abort("Cannot replace a directory with a generated file: #{File.join(output, blocked)}") if blocked
  uid = Process.euid if !File::ALT_SEPARATOR && lock.stat.sticky?
  if uid && !uid.zero? && lock.stat.uid != uid
    files.each do |file|
      destination = File.join(output, file)
      next if File.lstat(destination).uid == uid
      abort("Cannot replace another user's file in a sticky directory: #{destination}")
    rescue Errno::ENOENT
      next
    end
  end
  files.each { |file| File.rename(File.join(staging, file), File.join(output, file)) }
end
