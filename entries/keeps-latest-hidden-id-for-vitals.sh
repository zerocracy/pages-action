#!/usr/bin/env bash
# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

set -e -o pipefail

SELF=$1
BUNDLE_GEMFILE="${SELF}/Gemfile"
export BUNDLE_GEMFILE

bundle exec ruby -rfactbase -e '
  fb = Factbase.new
  40.downto(1) do |n|
    f = fb.insert
    f._id = n
    f.what = "dimensions-of-terrain"
    f.when = Time.utc(2026, 9, 5)
    f.total_files = n
    q = fb.insert
    q._id = n + 40
    q.what = "quality-of-service"
    q.when = Time.utc(2026, 9, 5)
    q.n_example = n
  end
  File.binwrite("test.fb", fb.export)
'

env "GITHUB_WORKSPACE=$(pwd)" \
  'JUDGES=bundle exec judges --offline' \
  'INPUT_FACTBASE=test.fb' \
  'INPUT_OUTPUT=output' \
  'INPUT_HIDDEN=_id,_time,_version' \
  'INPUT_TODAY=2026-09-06T00:00:00Z' \
  'INPUT_OPTIONS=testing=yes' \
  'INPUT_VERBOSE=false' \
  'INPUT_ADLESS=true' \
  'LATEST_VERSION=0.0.0' \
  "${SELF}/entry.sh" > log.txt 2>&1

bundle exec ruby -rjson -rnokogiri -ryaml -e '
  facts = JSON.parse(File.read("output/test.json"))
  raise "public IDs leaked" if facts.any? { |f| f.key?("_id") }
  yaml = YAML.safe_load_file("output/test.yaml", permitted_classes: [Time])
  raise "public YAML IDs leaked" if yaml.any? { |f| f.key?("_id") }
  xml = Nokogiri::XML(File.read("output/test.xml"))
  raise "public XML IDs leaked" unless xml.xpath("//_id").empty?
  vitals = Nokogiri::HTML(File.read("output/test-vitals.html"))
  values = vitals.xpath("//tr[td[1][normalize-space(.)=\"total_files\"]]/td[position()>1]").map { |n| n.text.strip }.reject(&:empty?)
  raise "latest terrain value not preserved: #{values.inspect}" unless values == ["40"]
  script = vitals.xpath("//script").map(&:text).find { |text| text.include?("qo_render('\''quality-of-service'\''") }
  raise "latest QoS value not preserved" unless script && script.match?(/label:\s*["\x27]Example["\x27][^}]*data:\s*\[40\]/)
'
test ! -e output/test.rich.xml
test ! -e output/.public.fb
