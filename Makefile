LUA ?= lua
LUA_VERSION ?= $(shell $(LUA) -e 'v=_VERSION:gsub("^Lua *","");print(v)')
FENNEL ?= ./fennel
FENNEL_OPTS ?= --require-as-include
SRC_DIR ?= src
# Prefer the vendored Fennel and local src modules over system-wide installs.
FENNEL_ENV ?= LUA_PATH="$(CURDIR)/?.lua;$(CURDIR)/$(SRC_DIR)/?.lua;;" FENNEL_PATH="$(CURDIR)/?.fnl;$(CURDIR)/$(SRC_DIR)/?.fnl;;"

DESTDIR ?=
PREFIX ?= /usr/local
BIN_DIR ?= $(PREFIX)/bin
MAN_DIR ?= $(PREFIX)/share/man/man1
LUA_LIB_DIR ?= $(PREFIX)/share/lua/$(LUA_VERSION)

FENNEL_LS ?= $(shell command -v fennel-ls 2>/dev/null \
	|| echo $(HOME)/.local/share/nvim/mason/bin/fennel-ls)

SRC=$(SRC_DIR)/cli.fnl $(SRC_DIR)/fennelfmt.fnl $(SRC_DIR)/indentation.fnl $(SRC_DIR)/config.fnl $(SRC_DIR)/classify.fnl $(SRC_DIR)/diff.fnl
SELF_HOSTED=$(SRC_DIR)/fennelfmt.fnl $(SRC_DIR)/cli.fnl $(SRC_DIR)/indentation.fnl $(SRC_DIR)/config.fnl $(SRC_DIR)/classify.fnl $(SRC_DIR)/diff.fnl $(SRC_DIR)/macrodebug.fnl test.fnl .fennelfmt.fnl

fennelfmt: $(SRC)
	echo "#!/usr/bin/env $(LUA)" > $@
	$(FENNEL_ENV) $(FENNEL) $(FENNEL_OPTS) --compile $(SRC_DIR)/cli.fnl >> $@
	chmod +x $@

fennelfmt.lua: $(SRC_DIR)/fennelfmt.fnl
	$(FENNEL_ENV) $(FENNEL) --compile $< > $@

indentation.lua: $(SRC_DIR)/indentation.fnl
	$(FENNEL_ENV) $(FENNEL) --compile $< > $@

config.lua: $(SRC_DIR)/config.fnl
	$(FENNEL_ENV) $(FENNEL) --compile $< > $@

classify.lua: $(SRC_DIR)/classify.fnl
	$(FENNEL_ENV) $(FENNEL) --compile $< > $@

diff.lua: $(SRC_DIR)/diff.fnl
	$(FENNEL_ENV) $(FENNEL) --compile $< > $@

selfhost: fennelfmt
	./fennelfmt --fix $(SELF_HOSTED)

# assumes you have a sibling checkout of Fennel
fennel.lua: ../fennel/fennel.lua ; cp $< $@
fennel: ../fennel/fennel ; cp $< $@

test: fennelfmt fennelfmt.lua indentation.lua config.lua classify.lua diff.lua
	$(FENNEL_ENV) $(FENNEL) test.fnl
count: ; cloc $(SRC_DIR)/fennelfmt.fnl
clean: ; rm -f fennelfmt fennelfmt.lua indentation.lua config.lua classify.lua diff.lua
lint: ; $(FENNEL_LS) --lint $(SRC)

install: fennelfmt fennelfmt.lua indentation.lua config.lua classify.lua diff.lua
	mkdir -p $(DESTDIR)$(BIN_DIR) && cp fennelfmt $(DESTDIR)$(BIN_DIR)/
	mkdir -p $(DESTDIR)$(LUA_LIB_DIR) && cp fennelfmt.lua indentation.lua config.lua classify.lua diff.lua $(DESTDIR)$(LUA_LIB_DIR)
	mkdir -p $(DESTDIR)$(MAN_DIR)
	cp fennelfmt.1 $(DESTDIR)$(MAN_DIR)/fennelfmt.1

uninstall:
	rm -f $(DESTDIR)$(BIN_DIR)/fennelfmt
	rm -f $(DESTDIR)$(LUA_LIB_DIR)/fennelfmt.lua
	rm -f $(DESTDIR)$(LUA_LIB_DIR)/indentation.lua
	rm -f $(DESTDIR)$(LUA_LIB_DIR)/config.lua
	rm -f $(DESTDIR)$(LUA_LIB_DIR)/classify.lua
	rm -f $(DESTDIR)$(LUA_LIB_DIR)/diff.lua
	rm -f $(DESTDIR)$(MAN_DIR)/fennelfmt.1

.PHONY: selfhost test check count clean lint install uninstall
