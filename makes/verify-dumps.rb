# frozen_string_literal: true

# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

require 'json'
require 'yaml'

json = JSON.parse(File.read('target/fb/pages/simple.json'))
yaml = YAML.safe_load_file('target/fb/pages/simple.yaml', permitted_classes: [Time])
unless json.is_a?(Array) && !json.empty? && json.all?(Hash)
  abort('Expected a nonempty array of facts in simple.json')
end
abort('simple.json and simple.yaml contain different facts') unless json == JSON.parse(yaml.to_json)
