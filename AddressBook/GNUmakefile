#
# Copyright (c) 2026 Simon Peter
# SPDX-License-Identifier: BSD-2-Clause
#
# The address book: AddressBook.framework (Framework), which every program
# uses for the cards, and the Address Book application (App), which links
# the framework built here.
#

PARTS = Framework App

.PHONY: all install uninstall clean distclean check $(PARTS)

all: $(PARTS)

$(PARTS):
	$(MAKE) -C $@ all

# The application links the framework built here
App: Framework

install:
	@for d in $(PARTS); do $(MAKE) -C $$d install || exit 1; done

uninstall:
	@for d in $(PARTS); do $(MAKE) -C $$d uninstall; done

clean distclean:
	@for d in $(PARTS) Tests/Model; do $(MAKE) -C $$d $@ || true; done

# The tests without a window, against the framework built here
check: Framework
	$(MAKE) -C Tests/Model
	@cd Tests/Model && for t in t_*.m; do ./obj/$${t%.m} || exit 1; done
