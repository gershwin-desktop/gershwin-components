# Host-side unit tests for the plist reader and the database layer. They
# need only libc, so they run on the build host (FreeBSD, Linux or macOS)
# with no nsswitch involved. `make check` builds and runs them.

CC?=		cc
CFLAGS?=	-O1 -g -Wall -Wextra -Werror
CFLAGS+=	-DDSDB_TEST -I..

dsdb_test: dsdb_test.c ../dsdb.c ../plist.c ../dsdb.h ../plist.h
	${CC} ${CFLAGS} -o $@ dsdb_test.c ../dsdb.c ../plist.c

# crypt(3) is in libc on OpenBSD and in libcrypt elsewhere.
CRYPT_LIBS!=	[ "$$(uname -s)" = OpenBSD ] || echo -lcrypt

chkpwd_test: chkpwd_test.c ../chkpwd.c ../dsdb.c ../plist.c ../chkpwd.h ../dsdb.h ../plist.h
	${CC} ${CFLAGS} -pthread -o $@ chkpwd_test.c ../chkpwd.c ../dsdb.c ../plist.c ${CRYPT_LIBS}

check: dsdb_test chkpwd_test
	./dsdb_test
	./chkpwd_test

clean:
	rm -f dsdb_test chkpwd_test
	rm -rf dsdb_test.dSYM

.PHONY: check clean
