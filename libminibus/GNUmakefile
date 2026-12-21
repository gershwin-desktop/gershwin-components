# libminibus is plain C and needs only libc and pthreads, so like minibus it is
# built with ordinary rules instead of gnustep-make. It installs a libdbus-1
# compatible library, header and dbus-1.pc into the SYSTEM domain.

CC ?= cc
CFLAGS ?= -O2
MB_SRC = ../minibus/src
CFLAGS += -std=gnu11 -Wall -Wextra -D_GNU_SOURCE -fPIC -fvisibility=hidden -DMB_REENTRANT \
	-Iinclude/dbus-1.0 -I$(MB_SRC) -Isrc
OBJDIR = obj
LIB_VERSION = 3.0.0
SONAME = libdbus-1.so.3

# The wire code (framing, validation, header building) is the daemon's own.
SRCS = src/dbus_misc.c src/dbus_message.c src/dbus_connection.c src/dbus_bus.c src/dbus_extra.c src/dbus_stubs.c
OBJS = $(SRCS:src/%.c=$(OBJDIR)/%.o) $(OBJDIR)/mb_msg.o
DEPS = $(OBJS:.o=.d)

# Where the SYSTEM domain keeps libraries and headers
LIBS_DIR ?= /System/Library/Libraries
HEADERS_DIR ?= /System/Library/Headers

UNAME := $(shell uname -s)
ifneq ($(UNAME),OpenBSD)
SOFLAGS = -shared -Wl,-soname,$(SONAME) -Wl,--version-script=libdbus.map
else
SOFLAGS = -shared
endif

.PHONY: all clean install check
all: $(OBJDIR)/libdbus-1.so $(OBJDIR)/libdbus-1.a $(OBJDIR)/dbus-1.pc

# The link name carries the SONAME so a test binary run from the build tree
# loads this library and not an installed libdbus.
$(OBJDIR)/libdbus-1.so: $(OBJS) libdbus.map
	$(CC) $(LDFLAGS) $(SOFLAGS) -o $@ $(OBJS) -pthread
	ln -sf libdbus-1.so $(OBJDIR)/$(SONAME)

$(OBJDIR)/libdbus-1.a: $(OBJS)
	rm -f $@
	$(AR) rcs $@ $(OBJS)

$(OBJDIR)/%.o: src/%.c
	@mkdir -p $(OBJDIR)
	$(CC) $(CFLAGS) -MMD -MP -c -o $@ $<

$(OBJDIR)/mb_msg.o: $(MB_SRC)/mb_msg.c
	@mkdir -p $(OBJDIR)
	$(CC) $(CFLAGS) -MMD -MP -c -o $@ $<

$(OBJDIR)/dbus-1.pc: dbus-1.pc.in
	@mkdir -p $(OBJDIR)
	sed -e 's|@LIBDIR@|$(LIBS_DIR)|g' -e 's|@INCLUDEDIR@|$(HEADERS_DIR)|g' $< > $@

clean:
	rm -rf $(OBJDIR)

install: all
	mkdir -p $(DESTDIR)$(LIBS_DIR)/pkgconfig $(DESTDIR)$(HEADERS_DIR)/dbus-1.0/dbus
	install -m 755 $(OBJDIR)/libdbus-1.so $(DESTDIR)$(LIBS_DIR)/libdbus-1.so.$(LIB_VERSION)
	ln -sf libdbus-1.so.$(LIB_VERSION) $(DESTDIR)$(LIBS_DIR)/$(SONAME)
	ln -sf libdbus-1.so.$(LIB_VERSION) $(DESTDIR)$(LIBS_DIR)/libdbus-1.so
	install -m 644 $(OBJDIR)/libdbus-1.a $(DESTDIR)$(LIBS_DIR)/libdbus-1.a
	install -m 644 $(OBJDIR)/dbus-1.pc $(DESTDIR)$(LIBS_DIR)/pkgconfig/dbus-1.pc
	install -m 644 include/dbus-1.0/dbus/dbus.h $(DESTDIR)$(HEADERS_DIR)/dbus-1.0/dbus/dbus.h

check: all
	cd Tests && ./run.sh

-include $(DEPS)
