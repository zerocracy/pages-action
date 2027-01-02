# SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
# SPDX-License-Identifier: MIT

.ONESHELL:
.PHONY: clean all assets prune-xsl install rake stylelint test entries entry rmi verify
.SILENT:
.DELETE_ON_ERROR:
.SHELLFLAGS := -x -e -o pipefail -c
SHELL := bash

SOURCES = $(foreach dir,$(wildcard judges lib),$(shell find $(dir) -type f -name '*.rb'))
SOURCE_DIRS = $(foreach dir,$(wildcard judges lib xsl js sass makes),$(shell find $(dir) -type d))
YAMLS = $(wildcard tests/*.yml)
FBS = $(subst tests/,target/fb/,${YAMLS:.yml=.fb})
HTMLS = $(subst fb/,html/,${FBS:.fb=.html})
VITALS = $(HTMLS:.html=-vitals.html)
XSLS = $(subst xsl/,target/xsl/,$(wildcard xsl/*.xsl))
JUDGES = bundle exec judges
DIRS = target target/html target/fb target/xsl target/css target/js
CSS = target/css/main.css
JS = target/js/main.js
JS_TEST = target/js/test.js
SAXON = target/saxon.jar
XMLRESOLVER = target/xmlresolver-6.1.1.jar target/xmlresolver-6.1.1-data.jar
PAGES_ACTION_VERSION ?= 0.0.0

.SECONDARY: $(FBS) $(patsubst target/fb/%.fb,target/output/%,$(FBS))

export
unexport GITHUB_STEP_SUMMARY

all: assets rake entry rmi verify entries

assets: prune-xsl $(XSLS) $(JS) $(CSS)

test: rake entries

prune-xsl: | target/xsl
	for file in target/xsl/*.xsl; do
		if [ -f "$$file" ] && [ ! -f "$${file#target/}" ]; then
			rm -f -- "$$file"
		fi
	done

target/xsl/%.xsl: xsl/%.xsl | prune-xsl
	cp "$<" "$@"

# An interrupted render can leave its output directory newer than all inputs.
INCOMPLETE := $(patsubst %/.rendering,%,$(wildcard target/output/*/.rendering))
ifneq ($(INCOMPLETE),)
.PHONY: retry-render
$(INCOMPLETE): retry-render
endif

target/output/%: target/fb/%.fb entry.sh html-minifier-config.json Makefile $(XSLS) $(CSS) $(JS_TEST) $(SAXON) | target/html
	export INPUT_VERBOSE=true
	export INPUT_OPTIONS=testing=yes
	export GITHUB_WORKSPACE=.
	export INPUT_FACTBASE=$<
	export INPUT_ADLESS=false
	export INPUT_COLUMNS=what,when,who
	export INPUT_HIGHLIGHTED=stale,tombstone
	export INPUT_HIDDEN=_id,_time,_version
	export INPUT_TODAY='2024-07-05T00:00:00Z'
	export INPUT_JS_FILE=$(JS_TEST)
	fb=$$(basename $<)
	fb=$${fb%.*}
	export INPUT_OUTPUT=target/output/$${fb}
	mkdir -p "$@"
	touch "$@/.rendering"
	./entry.sh
	rm "$@/.rendering"

# An explicit Vitals target otherwise shadows the validation rule for the other fixture.
.PHONY: $(filter $(HTMLS),$(VITALS))
$(VITALS): target/html/%-vitals.html: target/output/% | target/html
	$(if $(filter $@,$(HTMLS)),$(error tests/$*-vitals.yml and tests/$*.yml both produce $@))
	cp "$</$(@F)" "$@"

$(HTMLS:.html=-badge.svg): target/html/%-badge.svg: target/output/% | target/html
	cp "$</$(@F)" "$@"

target/html/%.html: target/output/% tests/%.yml target/html/%-vitals.html target/html/%-badge.svg
	n=$$(basename "$@")
	n=$${n%.*}
	cp "$$(dirname "$<")/$${n}/$${n}.html" "$$(dirname "$@")/$${n}.html"
	xpaths=$$( ruby -e 'require "yaml"; YAML.load_file(ARGV[0], permitted_classes: [Time])[0]["xpaths"].split("\n").each { |x| puts x }' "tests/$${n}.yml" )
	while IFS= read -r xpath; do
		matched=$$(xmllint --xpath "boolean($${xpath})" "$$(dirname "$<")/$${n}/$${n}-vitals.html")
		if [ "$${matched}" != true ]; then
			echo "XPath did not match: $${xpath}" >&2
			exit 1
		fi
	done <<< "$${xpaths}"
	for f in $${n} $${n}-vitals; do
		result=0
		tidy -e "$$(dirname "$@")/$${f}.html" || result=$$?
		if [ "$${result}" -gt 1 ]; then
			echo "tidy failed for $$(dirname "$@")/$${f}.html (status $${result})" >&2
			exit 1
		fi
	done

target/fb/%.fb: tests/%.yml Makefile $(SOURCES) | target/fb
	if [ -e "$@" ]; then $(JUDGES) trim --query='(always)' "$@"; fi
	$(JUDGES) import "$<" "$@"

rake: $(SAXON) $(HTMLS)
	bundle exec rake

stylelint: sass/*.scss
	stylelint --config-basedir "$$(npm root -g)" sass/*.scss

$(CSS): sass/*.scss stylelint Makefile | target/css
	sass --no-source-map --style=compressed --no-quiet --stop-on-error --no-charset sass/main.scss "$@"

$(JS): js/*.js js eslint.config.js Makefile | target/js
	eslint js/*.js
	uglifyjs js/*.js > "$@"

$(JS_TEST): $(JS) tests/symbols.js | target/js
	cat $^ > "$@"

entries: assets $(SAXON)
	./makes/entries.sh

clean:
	rm -rf target

# Saxon 13 requires Java 17+ and both XML Resolver artifacts from its Maven POM.
$(SAXON): maven_path = net/sf/saxon/Saxon-HE/13.1/Saxon-HE-13.1.jar
$(SAXON): Makefile $(XMLRESOLVER) | prune-resolvers
target/xmlresolver-6.1.1.jar: maven_path = org/xmlresolver/xmlresolver/6.1.1/xmlresolver-6.1.1.jar
target/xmlresolver-6.1.1-data.jar: maven_path = org/xmlresolver/xmlresolver/6.1.1/xmlresolver-6.1.1-data.jar
$(XMLRESOLVER): Makefile

# Java expands target/* to every jar, including resolver releases from older builds.
.PHONY: prune-resolvers
prune-resolvers: $(XMLRESOLVER)
	for jar in target/xmlresolver-*.jar; do
		[[ "$$jar" =~ ^target/xmlresolver-[0-9]+\.[0-9]+\.[0-9]+(-data)?\.jar$$ ]] || continue
		if [[ " $(XMLRESOLVER) " != *" $$jar "* ]]; then
			rm -f -- "$$jar"
		fi
	done

# A failing invocation must not delete a JAR another invocation just published.
.PRECIOUS: $(SAXON) $(XMLRESOLVER)
$(SAXON) $(XMLRESOLVER): | target
	p=$(maven_path)
	m2=$${HOME}/.m2/repository/$${p}
	stage=$$(mktemp -d "$@.XXXXXX")
	jar=$${stage}/$(@F)
	trap 'rm -f "$${jar}"; rmdir "$${stage}"' EXIT
	if [ -f "$${m2}" ] && [ -s "$${m2}" ]; then
		cp "$${m2}" "$${jar}"
	else
		wget --no-verbose --tries=3 --retry-on-http-error=429,500,502,503,504 -O "$${jar}" "https://repo.maven.apache.org/maven2/$${p}"
	fi
	test -s "$${jar}"
	mv "$${jar}" "$@"

install: $(SAXON) | target
	./makes/install.sh

entry: target/docker-image.txt target/fb/simple.fb
	./makes/entry-in-docker.sh "$$(cat target/docker-image.txt)" "$(MAKE_COMMAND)"

rmi: target/docker-image.txt
	img=$$(cat $<)
	docker rmi "$${img}"
	rm "$<"

verify: entry
	./makes/verify.sh

target/docker-image.txt: Makefile Dockerfile entry.sh $(SOURCES) $(SOURCE_DIRS) $(wildcard xsl/*.xsl js/*.js sass/*.scss makes/*.sh makes/*.rb) Gemfile Gemfile.lock html-minifier-config.json eslint.config.js .stylelintrc.json
	mkdir -p "$$(dirname $@)"
	docker build --iidfile "$@" --build-arg "VERSION=$(PAGES_ACTION_VERSION)" -t pages-action "$$(pwd)"

$(DIRS):
	mkdir -p "$@"
