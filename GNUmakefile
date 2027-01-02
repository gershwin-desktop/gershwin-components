GNUSTEP_INSTALLATION_DOMAIN = SYSTEM
# Top-level (phony) GNUmakefile for gershwin-components
# This makefile is intentionally minimal and "phony". It simply dispatches
# common targets to all first-level subdirectories that contain a Makefile.
# Use this from the top of the gershwin-components tree.

# Ensure GNUstep tools (plmerge, etc.) are findable even under sudo,
# which sanitises PATH by default.
GNUSTEP_TOOLS_DIR := /System/Library/Tools
export PATH := $(GNUSTEP_TOOLS_DIR):$(PATH)

# sudo also drops GNUSTEP_MAKEFILES, and most components include
# $(GNUSTEP_MAKEFILES)/common.make without looking it up themselves, which
# then fails with "No rule to make target '/common.make'".
ifeq ($(GNUSTEP_MAKEFILES),)
GNUSTEP_MAKEFILES := $(shell $(GNUSTEP_TOOLS_DIR)/gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null || gnustep-config --variable=GNUSTEP_MAKEFILES 2>/dev/null)
endif
ifeq ($(GNUSTEP_MAKEFILES),)
GNUSTEP_MAKEFILES := /System/Library/Makefiles
endif
export GNUSTEP_MAKEFILES

# Auto-detect first-level subdirectories that contain a Makefile, Makefile.in, or a configure script
SUBDIRS := $(sort $(shell for d in *; do \
	[ -d "$${d}" ] && [ "$$(readlink "$${d}")" != "." ] && \
	! [ -f "$${d}/.DISABLED" ] && \
	( [ -f "$${d}/GNUmakefile" ] || [ -f "$${d}/Makefile" ] || [ -f "$${d}/Makefile.in" ] || [ -x "$${d}/configure" ] || [ -f "$${d}/configure" ] ) && echo "$${d}"; \
	done))

# There is no Wine for OpenBSD, and Bottler is not ported to NetBSD yet.
ifneq ($(filter OpenBSD NetBSD,$(shell uname -s)),)
SUBDIRS := $(filter-out Bottler,$(SUBDIRS))
endif

# OpenBSD removed its Bluetooth stack in 2014, so there the pane would have
# nothing to show.
ifeq ($(shell uname -s),OpenBSD)
SUBDIRS := $(filter-out Bluetooth,$(SUBDIRS))
endif

# overlay-run is x86_64 code. OpenBSD lets no program change where it makes its
# system calls, so there is nothing to build there.
ifeq ($(filter Linux-x86_64 FreeBSD-amd64 NextBSD-amd64,$(shell uname -s)-$(shell uname -m)),)
SUBDIRS := $(filter-out overlay-run,$(SUBDIRS))
endif

.PHONY: all build clean install distclean help

all: build

# Components that link against the shared backend libraries must wait until
# Libraries have been installed.  During "gmake" (build only) we skip them
# because /System may not contain the libraries yet.  "sudo gmake install"
# installs Libraries first, then builds and installs these consumers.
# Build, DisplayConfig and Scanner link the PackageManager framework and thus
# have the same constraint.
ifneq ($(filter Libraries,$(SUBDIRS)),)
LIBRARY_CONSUMERS := $(filter AppGarden AppImageUpdate Bluetooth Bottler Menu Mail MIDI Network Sound Whisper Build Energy Mouse Keyboard Display SettingsApply networkmidid DisplayConfig Scanner,$(SUBDIRS))
else
LIBRARY_CONSUMERS :=
endif

NON_CONSUMERS := $(filter-out $(LIBRARY_CONSUMERS),$(SUBDIRS))

# Build: compile Libraries and everything that does not need them.
# Consumers (Menu, Network, Sound) are built during "gmake install" after
# Libraries have been placed in /System.
build: $(NON_CONSUMERS)
	@echo "Build completed for all components."

run_configure = echo "Preparing $(1) (running configure)"; ( cd $(1) && if command -v confiture >/dev/null 2>&1; then confiture || true; elif [ -x ./configure ]; then ./configure || true; elif [ -f configure ]; then sh configure || true; elif command -v autoreconf >/dev/null 2>&1; then autoreconf -i && ./configure || true; else echo "No configure tool found in $(1); skipping configure"; fi )

# For each subdir, if a Makefile.in or GNUmakefile.in exists and the generated
# Makefile/GNUmakefile is missing or older, run configure.
$(NON_CONSUMERS):
	@echo "Entering $@";
	@if ( [ -f "$@/Makefile.in" ] && ( [ ! -f "$@/Makefile" ] || [ "$@/Makefile.in" -nt "$@/Makefile" ] ) ) || \
	   ( [ -f "$@/GNUmakefile.in" ] && ( [ ! -f "$@/GNUmakefile" ] || [ "$@/GNUmakefile.in" -nt "$@/GNUmakefile" ] ) ); then \
		$(call run_configure,$@); \
	fi; \
	$(MAKE) -C $@;
	@echo "Leaving $@"

# Mail links the address book framework built in this tree, so under -j it
# waits for it (install goes in ASCII order, AddressBook first, anyway)
ifneq ($(filter AddressBook,$(NON_CONSUMERS)),)
ifneq ($(filter Mail,$(NON_CONSUMERS)),)
Mail: AddressBook
endif
endif

# Clean every subdir (non-fatal)
clean:
	@for d in $(SUBDIRS); do \
		if ( [ -f "$${d}/Makefile.in" ] && ( [ ! -f "$${d}/Makefile" ] || [ "$${d}/Makefile.in" -nt "$${d}/Makefile" ] ) ) || \
		   ( [ -f "$${d}/GNUmakefile.in" ] && ( [ ! -f "$${d}/GNUmakefile" ] || [ "$${d}/GNUmakefile.in" -nt "$${d}/GNUmakefile" ] ) ); then \
			$(call run_configure,$$$$d); \
		fi; \
		if [ -f "$${d}/Makefile" -o -f "$${d}/GNUmakefile" ]; then \
			echo "Cleaning $$d"; $(MAKE) -C $$d clean || true; \
		fi; \
	done

# Distclean: deeper clean if subdirs provide it
distclean: clean
	@for d in $(SUBDIRS); do \
		if ( [ -f "$${d}/Makefile.in" ] && ( [ ! -f "$${d}/Makefile" ] || [ "$${d}/Makefile.in" -nt "$${d}/Makefile" ] ) ) || \
		   ( [ -f "$${d}/GNUmakefile.in" ] && ( [ ! -f "$${d}/GNUmakefile" ] || [ "$${d}/GNUmakefile.in" -nt "$${d}/GNUmakefile" ] ) ); then \
			$(call run_configure,$$$$d); \
		fi; \
		if [ -f "$${d}/Makefile" -o -f "$${d}/GNUmakefile" ]; then \
			echo "Distclean $$d"; $(MAKE) -C $$d distclean || true; \
		fi; \
	done

# Install: Libraries first (so consumers can link), then everything else.
# For library consumers we also run their build step during install because
# they could not be compiled during "gmake" (no Libraries in /System yet).
install:
	@# Phase 1: install Libraries and the PackageManager framework so consumers
	@# can find their headers and .so files.
	@if [ -d "Libraries" ] && [ -f "Libraries/GNUmakefile" ]; then \
		echo "Installing Libraries..."; \
		if ( [ -f "Libraries/Makefile.in" ] && ( [ ! -f "Libraries/Makefile" ] || [ "Libraries/Makefile.in" -nt "Libraries/Makefile" ] ) ) || \
		   ( [ -f "Libraries/GNUmakefile.in" ] && ( [ ! -f "Libraries/GNUmakefile" ] || [ "Libraries/GNUmakefile.in" -nt "Libraries/GNUmakefile" ] ) ); then \
			$(call run_configure,Libraries); \
		fi; \
		$(MAKE) -C Libraries install; \
	fi
	@# Many panes link the PreferencePanes framework, and most sort before
	@# SystemPreferences.
	@if [ -d "SystemPreferences/PreferencePanes" ]; then \
		echo "Installing PreferencePanes framework..."; \
		$(MAKE) -C SystemPreferences/PreferencePanes install; \
	fi
	@if [ -d "PackageManager" ] && [ -f "PackageManager/GNUmakefile" ]; then \
		echo "Installing PackageManager framework..."; \
		$(MAKE) -C PackageManager install; \
	fi
	@# svgconvert renders the icons of Menu's status items during their
	@# build, and Phase 2 goes in ASCII order, which puts Menu before
	@# svgconvert.
	@if [ -d "svgconvert" ] && [ -f "svgconvert/GNUmakefile" ]; then \
		echo "Installing svgconvert..."; \
		$(MAKE) -C svgconvert install; \
	fi
	@# Phase 2: install everything else
	@for d in $(filter-out Libraries,$(SUBDIRS)); do \
		if ( [ -f "$${d}/Makefile.in" ] && ( [ ! -f "$${d}/Makefile" ] || [ "$${d}/Makefile.in" -nt "$${d}/Makefile" ] ) ) || \
		   ( [ -f "$${d}/GNUmakefile.in" ] && ( [ ! -f "$${d}/GNUmakefile" ] || [ "$${d}/GNUmakefile.in" -nt "$${d}/GNUmakefile" ] ) ); then \
			$(call run_configure,$$$$d); \
		fi; \
		if [ -f "$${d}/Makefile" -o -f "$${d}/GNUmakefile" ]; then \
			echo "Installing $$d"; \
			if ! $(MAKE) -C $$d install; then \
				echo "ERROR: install failed for $$d" >&2; \
				failed="$$failed $$d"; \
			fi; \
		fi; \
	done; \
	if [ -n "$$failed" ]; then \
		echo "" >&2; \
		echo "ERROR: the following components failed to install:$$failed" >&2; \
		exit 1; \
	fi

help:
	@echo "Top-level GNUmakefile for gershwin-components"; \
	echo "Available subdirectories:"; \
	printf '  %s\n' $(SUBDIRS); \
	echo "Targets: all (default), build, clean, distclean, install, help"

