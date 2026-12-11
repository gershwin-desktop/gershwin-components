/* MailTLS: an OpenSSL mailstream_low driver for libetpan (see MailTLS.h). */
#include "MailTLS.h"
#include <libetpan/mailstream_low.h>
#include <openssl/err.h>
#include <openssl/ssl.h>
#include <openssl/x509v3.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <unistd.h>

/* Where the systems keep their trusted certificates, for an OpenSSL whose own default finds none: Debian and Arch
 * (ca-certificates), FreeBSD (ca_root_nss, and the base system's bundle), OpenBSD (LibreSSL's base bundle). */
static const char *const ca_bundles[] = {
	"/etc/ssl/certs/ca-certificates.crt",
	"/etc/ssl/cert.pem",
	"/usr/local/share/certs/ca-root-nss.crt",
	"/usr/local/etc/ssl/cert.pem",
	NULL
};

/* One context (trusted certificates, protocol versions) shared by every connection, made on first use. */
static SSL_CTX *ctx;
static char ctx_err[160];
static pthread_once_t ctx_once = PTHREAD_ONCE_INIT;
static int key_index = -1;

/* Sessions to resume, by server: a reconnection (IDLE every half hour, each message sent, each token fetched) then
 * skips the certificate chain and its signature checks. TLS 1.2 gives the session with the handshake, TLS 1.3 as a
 * ticket after it; OpenSSL hands either to new_session(). The server still decides: a session it no longer knows
 * is a full handshake, as before. */
#define CACHE_SLOTS 16
static struct cached {
	char key[300];
	SSL_SESSION *session;
	unsigned long stamp;
} cache[CACHE_SLOTS];
static unsigned long cache_clock;
static pthread_mutex_t cache_lock = PTHREAD_MUTEX_INITIALIZER;

static void
cache_key(int fd, const char *host, char *key, size_t len)
{
	struct sockaddr_storage ss;
	socklen_t sl = sizeof(ss);
	int port = 0;
	if (getpeername(fd, (struct sockaddr *)&ss, &sl) == 0)
		port = ntohs(ss.ss_family == AF_INET6 ? ((struct sockaddr_in6 *)&ss)->sin6_port : ((struct sockaddr_in *)&ss)->sin_port);
	snprintf(key, len, "%s:%d", host, port);
}

/* OpenSSL's callback for a session it could resume later; returning 1 keeps the reference it gives */
static int
new_session(SSL *ssl, SSL_SESSION *session)
{
	const char *key = SSL_get_ex_data(ssl, key_index);
	int i, slot = -1;
	if (key == NULL)
		return 0;
	pthread_mutex_lock(&cache_lock);
	for (i = 0; i < CACHE_SLOTS; i++)
		if (cache[i].session != NULL && strcmp(cache[i].key, key) == 0)
			slot = i;
	for (i = 0; slot < 0 && i < CACHE_SLOTS; i++)
		if (cache[i].session == NULL)
			slot = i;
	if (slot < 0) {	/* full: the oldest goes */
		slot = 0;
		for (i = 1; i < CACHE_SLOTS; i++)
			if (cache[i].stamp < cache[slot].stamp)
				slot = i;
	}
	if (cache[slot].session != NULL)
		SSL_SESSION_free(cache[slot].session);
	snprintf(cache[slot].key, sizeof(cache[slot].key), "%s", key);
	cache[slot].session = session;
	cache[slot].stamp = ++cache_clock;
	pthread_mutex_unlock(&cache_lock);
	return 1;
}

/* offers the server's kept session, if any; 1 if one was offered */
static int
cache_offer(const char *key, SSL *ssl)
{
	int i, offered = 0;
	pthread_mutex_lock(&cache_lock);
	for (i = 0; i < CACHE_SLOTS; i++)
		if (cache[i].session != NULL && strcmp(cache[i].key, key) == 0) {
			offered = SSL_set_session(ssl, cache[i].session) == 1;
			cache[i].stamp = ++cache_clock;
		}
	pthread_mutex_unlock(&cache_lock);
	return offered;
}

static void
setup_ctx(void)
{
	int i, found = 0;
	SSL_load_error_strings();
	SSL_library_init();
	ctx = SSL_CTX_new(TLS_client_method());
	if (ctx == NULL) {
		snprintf(ctx_err, sizeof(ctx_err), "TLS: cannot make a context");
		return;
	}
	SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION);
	SSL_CTX_set_verify(ctx, SSL_VERIFY_PEER, NULL);
	if (SSL_CTX_set_default_verify_paths(ctx) == 1)
		found = 1;
	for (i = 0; ca_bundles[i] != NULL; i++)
		if (access(ca_bundles[i], R_OK) == 0 && SSL_CTX_load_verify_locations(ctx, ca_bundles[i], NULL) == 1)
			found = 1;
	ERR_clear_error();
	if (!found) {
		snprintf(ctx_err, sizeof(ctx_err), "TLS: no trusted certificates found on this system");
		SSL_CTX_free(ctx);
		ctx = NULL;
		return;
	}
	SSL_CTX_set_session_cache_mode(ctx, SSL_SESS_CACHE_CLIENT | SSL_SESS_CACHE_NO_INTERNAL_STORE);
	SSL_CTX_sess_set_new_cb(ctx, new_session);
	key_index = SSL_get_ex_new_index(0, NULL, NULL, NULL, NULL);
}

struct tls_data {
	int fd;
	int timeout_ms;
	SSL *ssl;
	char key[300];		/* host:port, for the session cache */
	int resumed;		/* the handshake resumed a kept session (no certificate came) */
};

/* A blocking call interrupted by a signal is retried. libetpan's own socket driver does not retry its select() and
 * fails the read instead; MAILAPP_DEBUG=1 counts the interruptions. */
static void
note_eintr(void)
{
	static int n;
	const char *d = getenv("MAILAPP_DEBUG");
	if (d && *d == '1')
		fprintf(stderr, "mail: poll interrupted by a signal (%d), retried\n", ++n);
}

static void
debug_failure(const char *what, int e)
{
	const char *d = getenv("MAILAPP_DEBUG");
	if (d && *d == '1')
		fprintf(stderr, "mail: socket %s failed: %s (thread %p)\n", what, e ? strerror(e) : "-", (void *)pthread_self());
}

/* waits at most timeout_ms for the socket to be readable: 1 readable, 0 timed out, -1 failed */
static int
wait_readable(struct tls_data *t)
{
	struct pollfd p = { t->fd, POLLIN, 0 };
	int r;
	while ((r = poll(&p, 1, t->timeout_ms)) < 0 && errno == EINTR)
		note_eintr();
	if (r < 0)
		debug_failure("poll", errno);
	return r;
}

static int
bio_send(struct tls_data *t, const unsigned char *buf, size_t len)
{
	ssize_t n;
	do
		n = write(t->fd, buf, len);
	while (n < 0 && errno == EINTR);
	return n < 0 ? -1 : (int)n;
}

static int
bio_recv(struct tls_data *t, unsigned char *buf, size_t len)
{
	ssize_t n;
	if (wait_readable(t) <= 0)
		return -1;
	while ((n = read(t->fd, buf, len)) < 0 && errno == EINTR)
		note_eintr();
	if (n < 0)	/* the end of the stream is how a server says goodbye (HTTP's Connection: close): not news */
		debug_failure("read", errno);
	return n < 0 ? -1 : (int)n;
}

static ssize_t
tls_read(mailstream_low *s, void *buf, size_t count)
{
	struct tls_data *t = s->data;
	int n = count > 0x7fffffff ? 0x7fffffff : (int)count;
	for (;;) {
		int r, e;
		/* what OpenSSL holds already is read without waiting; else the socket gets the timeout */
		if (SSL_pending(t->ssl) == 0 && wait_readable(t) <= 0)
			return -1;
		r = SSL_read(t->ssl, buf, n);
		if (r > 0)
			return r;
		e = SSL_get_error(t->ssl, r);
		/* TLS 1.3 tickets after the handshake are no data: OpenSSL keeps them (new_session) and asks to read on */
		if (e == SSL_ERROR_WANT_READ || e == SSL_ERROR_WANT_WRITE)
			continue;
		if (e == SSL_ERROR_SYSCALL && errno == EINTR) {
			note_eintr();
			continue;
		}
		if (e == SSL_ERROR_ZERO_RETURN)
			return 0;
		ERR_clear_error();
		return -1;
	}
}

static ssize_t
tls_write(mailstream_low *s, const void *buf, size_t count)
{
	struct tls_data *t = s->data;
	size_t done = 0;
	while (done < count) {
		size_t left = count - done;
		int r = SSL_write(t->ssl, (const unsigned char *)buf + done, left > 0x7fffffff ? 0x7fffffff : (int)left);
		if (r > 0) {
			done += (size_t)r;
			continue;
		}
		int e = SSL_get_error(t->ssl, r);
		if (e == SSL_ERROR_WANT_READ || e == SSL_ERROR_WANT_WRITE || (e == SSL_ERROR_SYSCALL && errno == EINTR))
			continue;
		ERR_clear_error();
		return done > 0 ? (ssize_t)done : -1;
	}
	return (ssize_t)done;
}

static int
tls_close(mailstream_low *s)
{
	struct tls_data *t = s->data;
	if (t->fd >= 0) {
		SSL_shutdown(t->ssl);
		ERR_clear_error();
		close(t->fd);
		t->fd = -1;
	}
	return 0;
}

static int
tls_get_fd(mailstream_low *s)
{
	return ((struct tls_data *)s->data)->fd;
}

static void
tls_free(mailstream_low *s)
{
	struct tls_data *t = s->data;
	SSL_free(t->ssl);
	free(t);
	free(s);
}

static mailstream_low_driver tls_driver = {
	tls_read, tls_write, tls_close, tls_get_fd, tls_free,
	NULL,	/* cancel */
	NULL,	/* get_cancel */
	NULL,	/* get_certificate_chain */
	NULL,	/* setup_idle */
	NULL,	/* unsetup_idle */
	NULL,	/* interrupt_idle */
};

/* ---- the same socket without TLS (plain connections, and before STARTTLS) ---- */

static ssize_t
plain_read(mailstream_low *s, void *buf, size_t count)
{
	struct tls_data *t = s->data;
	return bio_recv(t, buf, count);
}

static ssize_t
plain_write(mailstream_low *s, const void *buf, size_t count)
{
	struct tls_data *t = s->data;
	size_t done = 0;
	while (done < count) {
		int r = bio_send(t, (const unsigned char *)buf + done, count - done);
		if (r < 0)
			return done > 0 ? (ssize_t)done : -1;
		done += r;
	}
	return done;
}

static int
plain_close(mailstream_low *s)
{
	struct tls_data *t = s->data;
	if (t->fd >= 0) {
		close(t->fd);
		t->fd = -1;
	}
	return 0;
}

/* does not close the socket: STARTTLS hands it on to the TLS driver */
static void
plain_free(mailstream_low *s)
{
	free(s->data);
	free(s);
}

static mailstream_low_driver plain_driver = {
	plain_read, plain_write, plain_close, tls_get_fd, plain_free,
	NULL, NULL, NULL, NULL, NULL, NULL,
};

static const char *
verify_reason(long result)
{
	switch (result) {
	case X509_V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT:
	case X509_V_ERR_SELF_SIGNED_CERT_IN_CHAIN:
	case X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY:
	case X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT:
	case X509_V_ERR_CERT_UNTRUSTED:
		return "the certificate is not signed by a trusted authority";
	case X509_V_ERR_CERT_HAS_EXPIRED:
		return "the certificate has expired";
	case X509_V_ERR_CERT_NOT_YET_VALID:
		return "the certificate is not valid yet (is the clock right?)";
	case X509_V_ERR_HOSTNAME_MISMATCH:
		return "the certificate is for another host";
	default:
		return X509_verify_cert_error_string(result);
	}
}

/* TLS over a connected socket; the socket is the driver's on success, still the caller's on failure */
/* the name the certificate must carry: OpenSSL 4 replaced SSL_set1_host with SSL_set1_dnsname, which LibreSSL and
 * the OpenSSL 3 of the other systems do not have */
static int
expect_host(SSL *ssl, const char *host)
{
#if defined(OPENSSL_VERSION_MAJOR) && OPENSSL_VERSION_MAJOR >= 4 && !defined(LIBRESSL_VERSION_NUMBER)
	return SSL_set1_dnsname(ssl, host);
#else
	return SSL_set1_host(ssl, host);
#endif
}

static mailstream_low *
tls_open(int fd, const char *host, int timeout_s, char *err, size_t errlen)
{
	struct tls_data *t;
	mailstream_low *low;
	int r, offered;

	pthread_once(&ctx_once, setup_ctx);
	if (ctx == NULL) {
		snprintf(err, errlen, "%s", ctx_err);
		return NULL;
	}
	t = calloc(1, sizeof(*t));
	if (t == NULL)
		return NULL;
	t->fd = fd;
	t->timeout_ms = (timeout_s > 0 ? timeout_s : 60) * 1000;
	cache_key(fd, host, t->key, sizeof(t->key));
	t->ssl = SSL_new(ctx);
	if (t->ssl == NULL || SSL_set_fd(t->ssl, fd) != 1 || SSL_set_tlsext_host_name(t->ssl, host) != 1
	    || expect_host(t->ssl, host) != 1 || SSL_set_ex_data(t->ssl, key_index, t->key) != 1) {
		snprintf(err, errlen, "TLS setup failed");
		goto fail;
	}
	offered = cache_offer(t->key, t->ssl);
	/* the handshake on the blocking socket; the server gets the connection's timeout for each answer */
	{
		struct timeval tv = { t->timeout_ms / 1000, 0 };
		setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
		while ((r = SSL_connect(t->ssl)) != 1 && SSL_get_error(t->ssl, r) == SSL_ERROR_SYSCALL && errno == EINTR)
			note_eintr();
		tv.tv_sec = 0;
		setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
	}
	if (r != 1) {
		long v = SSL_get_verify_result(t->ssl);
		int e = SSL_get_error(t->ssl, r);
		if (v != X509_V_OK)
			snprintf(err, errlen, "Cannot verify %s: %s.", host, verify_reason(v));
		else if (e == SSL_ERROR_SYSCALL && (errno == EAGAIN || errno == EWOULDBLOCK))
			snprintf(err, errlen, "%s did not answer the TLS handshake.", host);
		else {
			char e2[120];
			unsigned long code = ERR_get_error();
			if (code != 0)
				ERR_error_string_n(code, e2, sizeof(e2));
			else
				snprintf(e2, sizeof(e2), "%s", errno ? strerror(errno) : "the connection was closed");
			snprintf(err, errlen, "TLS handshake with %s failed: %s", host, e2);
		}
		ERR_clear_error();
		goto fail;
	}
	t->resumed = offered && SSL_session_reused(t->ssl);
	{
		const char *d = getenv("MAILAPP_DEBUG");
		if (d && *d == '1')
			fprintf(stderr, "mail: TLS with %s: %s, %s%s\n", t->key, SSL_get_version(t->ssl),
			    SSL_get_cipher_name(t->ssl), t->resumed ? ", resumed" : "");
	}
	low = mailstream_low_new(t, &tls_driver);
	if (low != NULL)
		return low;
	snprintf(err, errlen, "out of memory");
fail:
	if (t->ssl != NULL)
		SSL_free(t->ssl);
	free(t);
	return NULL;
}

/* a TCP connection with a connect timeout (non-blocking connect + poll); the socket is left blocking */
static int
tcp_connect(const char *host, int port, int timeout_s, char *err, size_t errlen)
{
	struct addrinfo hints, *res, *ai;
	char portstr[16];
	int fd = -1, r, lasterr = 0;

	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_UNSPEC;
	hints.ai_socktype = SOCK_STREAM;
	snprintf(portstr, sizeof(portstr), "%d", port);
	if ((r = getaddrinfo(host, portstr, &hints, &res)) != 0) {
		snprintf(err, errlen, "Cannot find the server %s (%s).", host, gai_strerror(r));
		return -1;
	}
	for (ai = res; ai != NULL; ai = ai->ai_next) {
		fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
		if (fd < 0)
			continue;
		fcntl(fd, F_SETFD, FD_CLOEXEC);
		{
			int one = 1;
#ifdef SO_NOSIGPIPE
			/* the BSDs: a write to a closed connection fails instead of raising SIGPIPE (elsewhere main() ignores it) */
			setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
			setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &one, sizeof(one));
		}
		fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
		r = connect(fd, ai->ai_addr, ai->ai_addrlen);
		if (r < 0 && errno == EINPROGRESS) {
			struct pollfd p = { fd, POLLOUT, 0 };
			socklen_t sl = sizeof(lasterr);
			r = poll(&p, 1, timeout_s * 1000);
			if (r == 1 && getsockopt(fd, SOL_SOCKET, SO_ERROR, &lasterr, &sl) == 0 && lasterr == 0)
				r = 0;
			else {
				if (r == 0)
					lasterr = ETIMEDOUT;
				r = -1;
			}
		} else if (r < 0)
			lasterr = errno;
		if (r == 0) {
			fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK);
			break;
		}
		close(fd);
		fd = -1;
	}
	freeaddrinfo(res);
	if (fd < 0)
		snprintf(err, errlen, "Cannot connect to %s port %d: %s.", host, port, strerror(lasterr ? lasterr : ECONNREFUSED));
	return fd;
}

mailstream *
mail_tls_connect(const char *host, int port, int tls, int timeout_s, char *err, size_t errlen)
{
	mailstream *s;
	int fd;

	err[0] = '\0';
	fd = tcp_connect(host, port, timeout_s, err, errlen);
	if (fd < 0)
		return NULL;
	if (!tls) {
		struct tls_data *t = calloc(1, sizeof(*t));
		mailstream_low *low = t ? mailstream_low_new(t, &plain_driver) : NULL;
		s = low ? mailstream_new(low, 8192) : NULL;
		if (s == NULL) {
			close(fd);
			snprintf(err, errlen, "out of memory");
			return NULL;
		}
		t->fd = fd;
		t->timeout_ms = (timeout_s > 0 ? timeout_s : 60) * 1000;
		mailstream_low_set_timeout(low, timeout_s);
		return s;
	}
	mailstream_low *low = tls_open(fd, host, timeout_s, err, errlen);
	if (low == NULL) {
		close(fd);
		return NULL;
	}
	mailstream_low_set_timeout(low, timeout_s);
	s = mailstream_new(low, 8192);
	if (s == NULL) {
		mailstream_low_close(low);
		mailstream_low_free(low);
		snprintf(err, errlen, "out of memory");
	}
	return s;
}

int
mail_tls_starttls(mailstream *s, const char *host, char *err, size_t errlen)
{
	mailstream_low *plain = mailstream_get_low(s), *low;
	int fd = mailstream_low_get_fd(plain);
	if (fd < 0) {
		snprintf(err, errlen, "STARTTLS: no socket");
		return -1;
	}
	low = tls_open(fd, host, (int)plain->timeout, err, errlen);
	if (low == NULL)
		return -1;
	mailstream_low_set_timeout(low, plain->timeout);
	/* the plain driver's free does not close the descriptor, which TLS now owns */
	mailstream_low_free(plain);
	mailstream_set_low(s, low);
	return 0;
}

int
mail_tls_info(mailstream *s, const char **suite, int *resumed)
{
	mailstream_low *low = mailstream_get_low(s);
	if (low == NULL || low->driver != &tls_driver)
		return -1;
	struct tls_data *t = low->data;
	if (suite)
		*suite = SSL_get_cipher_name(t->ssl);
	if (resumed)
		*resumed = t->resumed;
	return 0;
}
