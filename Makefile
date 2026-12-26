LUA ?= lua
LUA_VERSION ?= $(shell $(LUA) -e 'v=_VERSION:gsub("^Lua *","");print(v)')
FENNEL ?= ./fennel
FENNEL_OPTS ?= --require-as-include
SRC_DIR ?= src
# Prefer the vendored Fennel, local src modules and bundled deps over system installs.
FENNEL_ENV ?= LUA_PATH="$(CURDIR)/?.lua;$(CURDIR)/$(SRC_DIR)/?.lua;$(CURDIR)/deps/?.lua;;" FENNEL_PATH="$(CURDIR)/?.fnl;$(CURDIR)/$(SRC_DIR)/?.fnl;;"

DESTDIR ?=
PREFIX ?= /usr/local
BIN_DIR ?= $(PREFIX)/bin
MAN_DIR ?= $(PREFIX)/share/man/man1

# Source modules bundled into the standalone fennelfmt binary.
SRC=$(SRC_DIR)/cli.fnl $(SRC_DIR)/fennelfmt.fnl $(SRC_DIR)/indentation.fnl $(SRC_DIR)/config.fnl $(SRC_DIR)/classify.fnl $(SRC_DIR)/diff.fnl
DEPS=deps/json.lua

fennelfmt: $(SRC) $(DEPS)
	@echo "#!/usr/bin/env $(LUA)" > $@
	$(FENNEL_ENV) $(FENNEL) $(FENNEL_OPTS) --compile $(SRC_DIR)/cli.fnl >> $@
	chmod +x $@

# Alias for building the standalone bundled binary.
bundle: fennelfmt

test:
	$(FENNEL_ENV) $(FENNEL) test.fnl

check: test

count: ; cloc $(SRC_DIR)/fennelfmt.fnl

clean:
	rm -f fennelfmt

install: fennelfmt
	mkdir -p $(DESTDIR)$(BIN_DIR) && cp fennelfmt $(DESTDIR)$(BIN_DIR)/
	mkdir -p $(DESTDIR)$(MAN_DIR)
	cp fennelfmt.1 $(DESTDIR)$(MAN_DIR)/fennelfmt.1

uninstall:
	rm -f $(DESTDIR)$(BIN_DIR)/fennelfmt
	rm -f $(DESTDIR)$(MAN_DIR)/fennelfmt.1

.PHONY: bundle test check count clean install uninstall
