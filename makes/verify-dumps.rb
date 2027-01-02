# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'yaml'

json = JSON.parse(File.read('target/fb/pages/simple.json'))
snapshot = File.read('target/fb/pages/simple.yaml')
abort('Expected a single YAML document in simple.yaml') unless YAML.parse_stream(snapshot).children.one?
yaml = YAML.safe_load(snapshot, permitted_classes: [Time], aliases: true)
unless json.is_a?(Array) && !json.empty? && json.all?(Hash)
  abort('Expected a nonempty array of facts in simple.json')
end
abort('simple.json and simple.yaml contain different facts') unless json == JSON.parse(yaml.to_json)
