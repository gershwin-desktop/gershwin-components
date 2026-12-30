/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* netbsd-bluetooth: NetBSD's Bluetooth stack behind the command line of
 * NextBSD's bluetooth(8), so that the Bluetooth pane and the menu extra
 * drive both systems with the same code and the same parsers.
 *
 * It keeps nothing running of its own. The work is done by what NetBSD
 * ships: btconfig(8) sets the controller up, bthcid(8) keeps the link keys
 * and answers PIN requests, btdevctl(8) attaches keyboards and mice, and
 * bta2dpd(8) with pad(4) plays sound on headphones and speakers.
 *
 * What can be read without being root (status, list, device, scan) is;
 * the verbs that change something need root, and the pane runs them
 * through sudo.
 *
 * NetBSD's stack pairs with a PIN only: it has no Secure Simple Pairing,
 * for which newer devices fall back to a PIN, and no Low Energy, so
 * LE-only devices are never found.
 *
 * Built on NetBSD only. */

#include <sys/param.h>
#include <sys/drvctlio.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/un.h>
#include <sys/wait.h>

#include <bluetooth.h>
#include <ctype.h>
#include <err.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <prop/proplib.h>
#include <sdp.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <dev/bluetooth/btdev.h>

#define STATE_DIR	"/var/db/gershwin-bluetooth"
#define DEVICES_FILE	STATE_DIR "/devices"
#define RUN_DIR		"/var/run"

/* The exit status for a pairing that needs the user, as bluetooth(8). */
#define EXIT_NEEDS_ANSWER	3

/* How long the user has to type a PIN on a keyboard. */
#define PIN_SECONDS		45

/* bta2dpd(8) reports no success; a device that refuses the stream or has
   none makes it exit within this time. */
#define AUDIO_SETTLE_SECONDS	4

/* A device name, as struct devlistargs holds one. */
#define DEVNAME_SIZE		16

#define SERVICE_HID		0x1
#define SERVICE_AUDIO		0x2

struct device {
	bdaddr_t	addr;
	uint32_t	class;
	unsigned	services;
	bool		autoconnect;
	char		name[HCI_UNIT_NAME_SIZE + 1];
};

static struct device	*devices;
static size_t		 ndevices;
static struct btreq	 unit;		/* the first controller */

extern char **environ;

__dead static void
usage(void)
{
	fprintf(stderr,
	    "usage: bluetooth status | list | device <address>\n"
	    "       bluetooth scan [-t seconds]\n"
	    "       bluetooth start | power on|off | discoverable on|off\n"
	    "       bluetooth pair <address> [--no-prompt]\n"
	    "       bluetooth confirm <address> <PIN>|no\n"
	    "       bluetooth connect | disconnect | unpair <address>\n"
	    "       bluetooth autoconnect <address> on|off\n");
	exit(2);
}

/* ---- running the system's own tools ---- */

/* Runs a tool without its output and returns its exit status, or 126 when
   it did not end by itself. */
static int
run(const char *path, ...)
{
	const char *argv[24];
	posix_spawn_file_actions_t fa;
	va_list ap;
	pid_t pid;
	int n = 0, status;

	argv[n++] = path;
	va_start(ap, path);
	while (n < (int)__arraycount(argv) - 1
	    && (argv[n] = va_arg(ap, const char *)) != NULL)
		n++;
	va_end(ap);
	argv[n] = NULL;

	posix_spawn_file_actions_init(&fa);
	posix_spawn_file_actions_addopen(&fa, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
	posix_spawn_file_actions_addopen(&fa, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
	posix_spawn_file_actions_addopen(&fa, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
	errno = posix_spawn(&pid, path, &fa, NULL, __UNCONST(argv), environ);
	posix_spawn_file_actions_destroy(&fa);
	if (errno != 0) {
		warn("%s", path);
		return 126;
	}
	while (waitpid(pid, &status, 0) == -1)
		if (errno != EINTR)
			return 126;
	return WIFEXITED(status) ? WEXITSTATUS(status) : 126;
}

static void
need_root(const char *verb)
{
	if (geteuid() != 0)
		errx(EXIT_FAILURE, "%s: must be run as root", verb);
}

/* ---- the controller ---- */

static bool
find_unit(void)
{
	int s;
	bool found;

	s = socket(PF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI);
	if (s == -1)
		return false;
	memset(&unit, 0, sizeof(unit));
	found = ioctl(s, SIOCNBTINFO, &unit) != -1;
	close(s);
	return found;
}

static void
need_unit(const char *verb, bool up)
{
	if (!find_unit())
		errx(EXIT_FAILURE, "%s: no Bluetooth controller", verb);
	if (up && (unit.btr_flags & BTF_UP) == 0)
		errx(EXIT_FAILURE, "%s: Bluetooth is off", verb);
}

/* Reads a setting of the controller; the reply starts with its status. */
static bool
read_setting(int s, uint16_t opcode, void *value, size_t length)
{
	struct bt_devreq req;
	uint8_t reply[1 + HCI_UNIT_NAME_SIZE];

	memset(&req, 0, sizeof(req));
	memset(reply, 0, sizeof(reply));
	req.opcode = opcode;
	req.rparam = reply;
	req.rlen = length + 1;
	if (bt_devreq(s, &req, 3) == -1 || reply[0] != 0)
		return false;
	memcpy(value, reply + 1, length);
	return true;
}

/* Returns the process id of a daemon, or 0. pgrep(1) -x is no help: it
   compares with the path the daemon was started by. */
static pid_t
daemon_pid(const char *name)
{
	int mib[] = { CTL_KERN, KERN_PROC2, KERN_PROC_ALL, 0,
	    sizeof(struct kinfo_proc2), 0 };
	struct kinfo_proc2 *procs;
	size_t size, i;
	pid_t pid = 0;

	if (sysctl(mib, __arraycount(mib), NULL, &size, NULL, 0) == -1)
		return 0;
	size += size / 4;	/* for those that start meanwhile */
	mib[5] = size / sizeof(*procs);
	if ((procs = malloc(size)) == NULL)
		err(EXIT_FAILURE, NULL);
	if (sysctl(mib, __arraycount(mib), procs, &size, NULL, 0) == 0)
		for (i = 0; i < size / sizeof(*procs) && pid == 0; i++)
			if (strcmp(procs[i].p_comm, name) == 0
			    && procs[i].p_stat != LSZOMB)
				pid = procs[i].p_pid;
	free(procs);
	return pid;
}

/* Turns the controller on, set up as /etc/rc.d/bluetooth does, but not
   discoverable: that is the user's to turn on. Never waits long for a
   controller that does not answer, as those that need a firmware NetBSD
   cannot load do not: the kernel gives up after five seconds. */
static bool
power_on(void)
{
	char host[MAXHOSTNAMELEN], *dot;

	if (run("/usr/sbin/btconfig", unit.btr_name, "up", NULL) != 0)
		return false;
	if (gethostname(host, sizeof(host)) != 0 || host[0] == '\0')
		strlcpy(host, "NetBSD", sizeof(host));
	host[sizeof(host) - 1] = '\0';
	if ((dot = strchr(host, '.')) != NULL)
		*dot = '\0';
	/* Class: a desktop computer. */
	run("/usr/sbin/btconfig", unit.btr_name, "switch", "hold", "sniff",
	    "park", "master", NULL);
	run("/usr/sbin/btconfig", unit.btr_name, "class", "0x000104", "name",
	    host, "pscan", "-iscan", "-auth", "-encrypt", NULL);
	if (daemon_pid("bthcid") == 0)
		run("/usr/sbin/bthcid", NULL);
	if (daemon_pid("sdpd") == 0)
		run("/usr/sbin/sdpd", NULL);
	return find_unit() && (unit.btr_flags & BTF_UP) != 0;
}

/* ---- the paired devices ---- */

static bool
parse_address(const char *text, bdaddr_t *addr)
{
	return bt_aton(text, addr) != 0 && !bdaddr_any(addr);
}

static struct device *
find_device(const bdaddr_t *addr)
{
	for (size_t i = 0; i < ndevices; i++)
		if (bdaddr_same(&devices[i].addr, addr))
			return &devices[i];
	return NULL;
}

static struct device *
add_device(const bdaddr_t *addr)
{
	struct device *d = find_device(addr);

	if (d != NULL)
		return d;
	devices = reallocarray(devices, ndevices + 1, sizeof(*devices));
	if (devices == NULL)
		err(EXIT_FAILURE, "devices");
	d = &devices[ndevices++];
	memset(d, 0, sizeof(*d));
	bdaddr_copy(&d->addr, addr);
	return d;
}

/* One line per device: address, class, services, auto-connect, name. The
   name comes last and is the only field that can hold spaces. Holds no
   keys, those stay with bthcid(8), so everyone may read it. */
static void
load_devices(void)
{
	char *line = NULL, address[32];
	size_t size = 0;
	ssize_t length;
	unsigned class, services, autoconnect;
	int offset;
	bdaddr_t addr;
	FILE *f = fopen(DEVICES_FILE, "r");

	if (f == NULL)
		return;
	while ((length = getline(&line, &size, f)) > 0) {
		if (line[length - 1] == '\n')
			line[length - 1] = '\0';
		offset = 0;
		if (sscanf(line, "%31s %x %x %u %n", address, &class, &services,
		    &autoconnect, &offset) < 4 || offset == 0
		    || !parse_address(address, &addr))
			continue;
		struct device *d = add_device(&addr);
		d->class = class;
		d->services = services;
		d->autoconnect = autoconnect != 0;
		strlcpy(d->name, line + offset, sizeof(d->name));
	}
	free(line);
	fclose(f);
}

static void
save_devices(void)
{
	FILE *f;

	if (mkdir(STATE_DIR, 0755) == -1 && errno != EEXIST)
		err(EXIT_FAILURE, "%s", STATE_DIR);
	umask(022);
	if ((f = fopen(DEVICES_FILE ".new", "w")) == NULL)
		err(EXIT_FAILURE, "%s", DEVICES_FILE);
	for (size_t i = 0; i < ndevices; i++)
		fprintf(f, "%s %06x %x %d %s\n", bt_ntoa(&devices[i].addr, NULL),
		    devices[i].class, devices[i].services,
		    devices[i].autoconnect, devices[i].name);
	if (fclose(f) != 0 || rename(DEVICES_FILE ".new", DEVICES_FILE) == -1)
		err(EXIT_FAILURE, "%s", DEVICES_FILE);
}

/* A name as one line of printable text; UTF-8 passes through. */
static void
clean_name(char *name)
{
	for (char *p = name; *p != '\0'; p++)
		if ((unsigned char)*p < ' ' || *p == 0x7f)
			*p = ' ';
	for (size_t n = strlen(name); n > 0 && name[n - 1] == ' '; n--)
		name[n - 1] = '\0';
}

/* ---- keyboards and mice ---- */

/* The bthidev(4) that serves the device, "" when none is attached. */
static void
find_hid(const bdaddr_t *addr, char *found, size_t size)
{
	int fd = open(DRVCTLDEV, O_RDONLY);

	found[0] = '\0';
	if (fd == -1)
		return;
	for (int hub = 0; hub < 8 && found[0] == '\0'; hub++) {
		char children[32][DEVNAME_SIZE];
		struct devlistargs list;

		memset(&list, 0, sizeof(list));
		snprintf(list.l_devname, sizeof(list.l_devname), "bthub%d", hub);
		list.l_childname = children;
		list.l_children = __arraycount(children);
		if (ioctl(fd, DRVLISTDEV, &list) == -1)
			continue;
		for (size_t i = 0; i < MIN(list.l_children, __arraycount(children)); i++) {
			prop_dictionary_t command, args, result = NULL, data;
			prop_data_t raddr;

			if (strncmp(children[i], "bthidev", 7) != 0)
				continue;
			command = prop_dictionary_create();
			args = prop_dictionary_create();
			prop_dictionary_set_string(command, "drvctl-command", "get-properties");
			prop_dictionary_set_string(args, "device-name", children[i]);
			prop_dictionary_set_and_rel(command, "drvctl-arguments", args);
			if (prop_dictionary_sendrecv_ioctl(command, fd, DRVCTLCOMMAND, &result) == 0
			    && result != NULL) {
				data = prop_dictionary_get(result, "drvctl-result-data");
				raddr = data != NULL ? prop_dictionary_get(data, BTDEVraddr) : NULL;
				if (raddr != NULL && prop_data_size(raddr) == sizeof(*addr)
				    && memcmp(prop_data_value(raddr), addr, sizeof(*addr)) == 0)
					strlcpy(found, children[i], size);
				prop_object_release(result);
			}
			prop_object_release(command);
		}
	}
	close(fd);
}

/* Whether the kernel's last word about a bthidev(4) was that its device
   connected. It exports that state nowhere else than in its messages. */
static bool
hid_connected(const char *name)
{
	char *log = NULL, *line, *next, *p;
	size_t size = 0, length = strlen(name);
	bool connected = false;

	if (sysctlbyname("kern.msgbuf", NULL, &size, NULL, 0) == -1
	    || (log = calloc(1, size + 1)) == NULL
	    || sysctlbyname("kern.msgbuf", log, &size, NULL, 0) == -1) {
		free(log);
		return false;
	}
	/* The buffer is a ring and starts with NULs until it is full. */
	for (size_t i = 0; i < size; i++)
		if (log[i] == '\0')
			log[i] = '\n';
	for (line = log; line != NULL; line = next) {
		if ((next = strchr(line, '\n')) != NULL)
			*next++ = '\0';
		if (line[0] == '[' && (p = strstr(line, "] ")) != NULL)
			line = p + 2;
		if (strncmp(line, name, length) != 0)
			continue;
		if (strcmp(line + length, ": connected") == 0)
			connected = true;
		else if (strncmp(line + length, ": disconnected", 14) == 0
		    || strncmp(line + length, " at bthub", 9) == 0)
			connected = false;
	}
	free(log);
	return connected;
}

static bool
attach_hid(const struct device *d, bool query)
{
	const char *address = bt_ntoa(&d->addr, NULL);

	return query
	    ? run("/usr/sbin/btdevctl", "-A", "-q", "-a", address, "-d",
		unit.btr_name, "-s", "HID", NULL) == 0
	    : run("/usr/sbin/btdevctl", "-A", "-a", address, "-d",
		unit.btr_name, "-s", "HID", NULL) == 0;
}

/* ---- headphones and speakers ---- */

static void
audio_pidfile(const bdaddr_t *addr, char *path, size_t size)
{
	snprintf(path, size, RUN_DIR "/gershwin-bluetooth-audio.%s", bt_ntoa(addr, NULL));
}

/* The process that keeps the device's sound going, 0 when none does. */
static pid_t
audio_pid(const bdaddr_t *addr)
{
	char path[PATH_MAX];
	int pid = 0;
	FILE *f;

	audio_pidfile(addr, path, sizeof(path));
	if ((f = fopen(path, "r")) == NULL)
		return 0;
	if (fscanf(f, "%d", &pid) != 1 || pid <= 1)
		pid = 0;
	fclose(f);
	/* EPERM: it runs, as root. */
	if (pid != 0 && kill(pid, 0) == -1 && errno != EPERM)
		pid = 0;
	return pid;
}

/* The index audiocfg(1) gives the default audio device, or with pad the
   newest one on a pad(4); -1 when there is none. */
static int
audio_index(bool pad)
{
	char line[256], mark, name[32], parent[32];
	int index, found = -1;
	FILE *f = popen("/usr/bin/audiocfg list 2>/dev/null", "r");

	if (f == NULL)
		return -1;
	while (fgets(line, sizeof(line), f) != NULL) {
		if (sscanf(line, "%d: [%c] %31s @ %31[^:]", &index, &mark, name, parent) != 4)
			continue;
		if (pad ? strncmp(parent, "pad", 3) == 0 : mark == '*')
			found = index;
	}
	pclose(f);
	return found;
}

static void
set_default_audio(int index)
{
	char text[16];

	snprintf(text, sizeof(text), "%d", index);
	run("/usr/bin/audiocfg", "default", text, NULL);
}

static volatile sig_atomic_t stop_audio;

static void
on_term(int sig)
{
	(void)sig;
	stop_audio = 1;
}

/* Plays what programs send to the default sound device on the headphones,
   until they go away or this process is told to stop, then gives the
   default back. Tells the caller through ready whether it began. */
__dead static void
keep_audio(const struct device *d, int ready)
{
	char path[PATH_MAX];
	struct sigaction sa;
	int before, status, index;
	pid_t pid;
	FILE *f;

	setsid();
	(void)chdir("/");
	for (int fd = 0; fd <= STDERR_FILENO; fd++) {
		int null = open("/dev/null", O_RDWR);
		if (null != -1 && null != fd) {
			dup2(null, fd);
			close(null);
		}
	}
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_term;	/* no SA_RESTART: waitpid must return */
	sigaction(SIGTERM, &sa, NULL);

	before = audio_index(false);
	pid = fork();
	if (pid == 0) {
		close(ready);
		execl("/usr/sbin/bta2dpd", "bta2dpd", "-n", "-d", unit.btr_name,
		    "-a", bt_ntoa(&d->addr, NULL), "/dev/pad", (char *)NULL);
		_exit(127);
	}
	if (pid == -1)
		_exit(EXIT_FAILURE);
	for (int i = 0; i < AUDIO_SETTLE_SECONDS * 10; i++) {
		if (waitpid(pid, &status, WNOHANG) == pid)
			_exit(EXIT_FAILURE);
		usleep(100000);
	}

	audio_pidfile(&d->addr, path, sizeof(path));
	umask(022);
	if ((f = fopen(path, "w")) != NULL) {
		fprintf(f, "%d\n", (int)getpid());
		fclose(f);
	}
	if ((index = audio_index(true)) != -1)
		set_default_audio(index);
	(void)write(ready, "y", 1);
	close(ready);

	for (;;) {
		if (stop_audio)
			kill(pid, SIGTERM);
		if (waitpid(pid, &status, 0) == pid || errno == ECHILD)
			break;
	}
	unlink(path);
	/* The pad is gone; indexes below it did not move. */
	if (before != -1)
		set_default_audio(before);
	_exit(EXIT_SUCCESS);
}

static bool
start_audio(const struct device *d)
{
	int ready[2];
	char answer = 'n';
	pid_t pid;

	if (audio_pid(&d->addr) != 0)
		return true;
	if (pipe(ready) == -1)
		err(EXIT_FAILURE, "pipe");
	fflush(NULL);
	pid = fork();
	if (pid == 0) {
		close(ready[0]);
		keep_audio(d, ready[1]);
	}
	close(ready[1]);
	if (pid != -1 && read(ready[0], &answer, 1) != 1)
		answer = 'n';
	close(ready[0]);
	return answer == 'y';
}

static void
stop_audio_of(const bdaddr_t *addr)
{
	pid_t pid = audio_pid(addr);

	if (pid == 0)
		return;
	kill(pid, SIGTERM);
	for (int i = 0; i < 50 && audio_pid(addr) != 0; i++)
		usleep(100000);
}

/* ---- connections ---- */

static bool
is_connected(const struct device *d)
{
	char hid[DEVNAME_SIZE];

	if (audio_pid(&d->addr) != 0)
		return true;
	find_hid(&d->addr, hid, sizeof(hid));
	return hid[0] != '\0' && hid_connected(hid);
}

/* Opens a channel to the device's service directory, which every device
   has. With auth, the controllers pair first when they share no key, and
   that is all a pairing takes. Returns 0 or an errno value. */
static int
reach(const bdaddr_t *addr, bool auth)
{
	struct sockaddr_bt sa;
	int s, mode = L2CAP_LM_AUTH, error = 0;

	s = socket(PF_BLUETOOTH, SOCK_SEQPACKET, BTPROTO_L2CAP);
	if (s == -1)
		return errno;
	memset(&sa, 0, sizeof(sa));
	sa.bt_len = sizeof(sa);
	sa.bt_family = AF_BLUETOOTH;
	bdaddr_copy(&sa.bt_bdaddr, &unit.btr_bdaddr);
	if ((auth && setsockopt(s, BTPROTO_L2CAP, SO_L2CAP_LM, &mode, sizeof(mode)) == -1)
	    || bind(s, (struct sockaddr *)&sa, sizeof(sa)) == -1)
		error = errno;
	bdaddr_copy(&sa.bt_bdaddr, addr);
	sa.bt_psm = L2CAP_PSM_SDP;
	if (error == 0 && connect(s, (struct sockaddr *)&sa, sizeof(sa)) == -1)
		error = errno;
	close(s);
	return error;
}

static const char *
reason(int error)
{
	switch (error) {
	case EHOSTDOWN:
	case EHOSTUNREACH:
	case ETIMEDOUT:
		return "the device does not answer";
	case EACCES:
	case EPERM:
	case ECONNABORTED:
	case ECONNREFUSED:
		return "the device refused";
	default:
		return strerror(error);
	}
}

static bool
offers(sdp_session_t session, uint16_t service)
{
	uint8_t buf[8];
	sdp_data_t pattern, seq;
	uint32_t handle;
	int count = 1;

	seq.next = buf;
	seq.end = buf + sizeof(buf);
	pattern.next = buf;
	sdp_put_uuid16(&seq, service);
	pattern.end = seq.next;
	return sdp_service_search(session, &pattern, &handle, &count) && count > 0;
}

static unsigned
query_services(const bdaddr_t *addr)
{
	sdp_session_t session = sdp_open(&unit.btr_bdaddr, addr);
	unsigned services = 0;

	if (session == NULL)
		return 0;
	if (offers(session, SDP_SERVICE_CLASS_HUMAN_INTERFACE_DEVICE))
		services |= SERVICE_HID;
	if (offers(session, SDP_SERVICE_CLASS_AUDIO_SINK))
		services |= SERVICE_AUDIO;
	sdp_close(session);
	return services;
}

/* NULL on success, else why not. */
static const char *
connect_device(const struct device *d, bool first)
{
	char hid[DEVNAME_SIZE];
	int error;

	if (d->services == 0)
		return "this kind of device is not supported";
	if (d->services & SERVICE_HID) {
		find_hid(&d->addr, hid, sizeof(hid));
		if (hid[0] != '\0' && !hid_connected(hid)) {
			/* It waits for the device to call; call it instead. */
			run("/usr/sbin/btdevctl", "-D", "-a", bt_ntoa(&d->addr, NULL),
			    "-d", unit.btr_name, "-s", "HID", NULL);
			hid[0] = '\0';
		}
		if (hid[0] == '\0' && !attach_hid(d, first))
			return "the input device could not be attached";
	}
	if (d->services & SERVICE_AUDIO) {
		if (audio_pid(&d->addr) != 0)
			return NULL;
		if ((error = reach(&d->addr, true)) != 0)
			return reason(error);
		if (!start_audio(d))
			return "the device did not accept sound";
	}
	if (d->services & SERVICE_HID) {
		/* The kernel connects by itself, now or whenever the device
		   wakes up; give it a moment so the user sees the result. */
		for (int i = 0; i < 80; i++) {
			find_hid(&d->addr, hid, sizeof(hid));
			if (hid[0] != '\0' && hid_connected(hid))
				return NULL;
			usleep(100000);
		}
		return "waiting for the device; press a key or button on it";
	}
	return NULL;
}

static void
disconnect_device(const struct device *d)
{
	char hid[DEVNAME_SIZE];

	stop_audio_of(&d->addr);
	find_hid(&d->addr, hid, sizeof(hid));
	if (hid[0] != '\0')
		run("/usr/sbin/btdevctl", "-D", "-a", bt_ntoa(&d->addr, NULL),
		    "-d", unit.btr_name, "-s", "HID", NULL);
}

/* ---- looking around ---- */

/* The names of BluetoothKindName(), in bluetooth(8)'s lower case. */
static const char *
kind_name(uint32_t class)
{
	unsigned minor = (class >> 2) & 0x3f;

	switch ((class >> 8) & 0x1f) {
	case 0x01: return "computer";
	case 0x02: return "phone";
	case 0x03: return "network";
	case 0x04:
		switch (minor) {
		case 0x01: return "headset";
		case 0x02: return "hands-free";
		case 0x05: return "speaker";
		case 0x06: return "headphones";
		case 0x0a: return "hifi audio";
		default: return "audio";
		}
	case 0x05:
		switch (minor & 0x30) {
		case 0x10: return "keyboard";
		case 0x20: return "mouse";
		case 0x30: return "keyboard+mouse";
		default: return "peripheral";
		}
	case 0x06: return "imaging";
	case 0x07: return "wearable";
	case 0x08: return "toy";
	case 0x09: return "health";
	default: return "-";
	}
}

static bool
is_keyboard(uint32_t class)
{
	return ((class >> 8) & 0x1f) == 0x05 && (class & 0x40) != 0;
}

static void
seen_file(const char *mode, FILE **f)
{
	char path[PATH_MAX];

	/* What the last scan found, for "pair" to know the class and name of
	   a device it is given only the address of. Written by the user who
	   scanned, read by root, so it is only ever parsed as text. */
	snprintf(path, sizeof(path), "/tmp/.gershwin-bluetooth-seen.%d",
	    getenv("SUDO_UID") != NULL && geteuid() == 0
	    ? atoi(getenv("SUDO_UID")) : (int)getuid());
	if (*mode == 'w') {
		int fd;
		unlink(path);
		fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600);
		*f = fd == -1 ? NULL : fdopen(fd, "w");
	} else {
		int fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
		struct stat st;
		if (fd != -1 && (fstat(fd, &st) == -1 || !S_ISREG(st.st_mode))) {
			close(fd);
			fd = -1;
		}
		*f = fd == -1 ? NULL : fdopen(fd, "r");
	}
}

static void
recall_seen(struct device *d)
{
	char *line = NULL, address[32];
	size_t size = 0;
	ssize_t length;
	unsigned class;
	int offset;
	bdaddr_t addr;
	FILE *f;

	seen_file("r", &f);
	if (f == NULL)
		return;
	while ((length = getline(&line, &size, f)) > 0) {
		if (line[length - 1] == '\n')
			line[length - 1] = '\0';
		offset = 0;
		if (sscanf(line, "%31s %x %n", address, &class, &offset) < 2
		    || offset == 0 || !parse_address(address, &addr)
		    || !bdaddr_same(&addr, &d->addr))
			continue;
		d->class = class & 0xffffff;
		strlcpy(d->name, line + offset, sizeof(d->name));
		clean_name(d->name);
	}
	free(line);
	fclose(f);
}

static int
scan(int seconds)
{
	struct bt_devinquiry *found = NULL;
	FILE *seen;
	time_t deadline;
	int s, count;

	need_unit("scan", true);
	fprintf(stderr, "scanning for %d seconds...\n", seconds);
	count = bt_devinquiry(unit.btr_name, seconds, 32, &found);
	if (count == -1)
		err(EXIT_FAILURE, "scan");
	if (count == 0) {
		printf("no devices found\n");
		return EXIT_SUCCESS;
	}
	s = bt_devopen(unit.btr_name, 0);
	seen_file("w", &seen);
	deadline = time(NULL) + 20;
	printf("%-24s %-28s %-15s %-6s %-12s %s\n",
	    "ADDRESS", "NAME", "CLASS", "LINK", "SIGNAL", "PAIRED");
	for (int i = 0; i < count; i++) {
		hci_remote_name_req_cp ask;
		hci_remote_name_req_compl_ep reply;
		struct bt_devreq req;
		struct device *known = find_device(&found[i].bdaddr);
		char name[HCI_UNIT_NAME_SIZE + 1] = "", signal[16];
		uint32_t class = found[i].dev_class[0] | found[i].dev_class[1] << 8
		    | (uint32_t)found[i].dev_class[2] << 16;

		memset(&ask, 0, sizeof(ask));
		memset(&reply, 0, sizeof(reply));
		memset(&req, 0, sizeof(req));
		bdaddr_copy(&ask.bdaddr, &found[i].bdaddr);
		ask.page_scan_rep_mode = found[i].pscan_rep_mode;
		ask.clock_offset = found[i].clock_offset;
		req.opcode = HCI_CMD_REMOTE_NAME_REQ;
		req.event = HCI_EVENT_REMOTE_NAME_REQ_COMPL;
		req.cparam = &ask;
		req.clen = sizeof(ask);
		req.rparam = &reply;
		req.rlen = sizeof(reply);
		if (s != -1 && time(NULL) < deadline && bt_devreq(s, &req, 7) != -1
		    && reply.status == 0) {
			memcpy(name, reply.name, HCI_UNIT_NAME_SIZE);
			clean_name(name);
		}
		snprintf(signal, sizeof(signal), "%d", found[i].rssi);
		printf("%-24s %-28.28s %-15s %-6s %-12s %s\n",
		    bt_ntoa(&found[i].bdaddr, NULL), name[0] != '\0' ? name : "-",
		    kind_name(class), "BR/EDR", signal, known != NULL ? "yes" : "no");
		if (seen != NULL)
			fprintf(seen, "%s %06x %s\n", bt_ntoa(&found[i].bdaddr, NULL),
			    class, name);
	}
	if (seen != NULL)
		fclose(seen);
	if (s != -1)
		close(s);
	free(found);
	return EXIT_SUCCESS;
}

static int
status(void)
{
	uint8_t enabled = 0;
	char name[HCI_UNIT_NAME_SIZE + 1] = "";
	bool on;
	int s;

	if (!find_unit()) {
		printf("state:         idle (no controller)\npaired:        %zu\n"
		    "controllers:   none\n", ndevices);
		return EXIT_SUCCESS;
	}
	on = (unit.btr_flags & BTF_UP) != 0 && (unit.btr_flags & BTF_INIT) == 0;
	if (on && (s = bt_devopen(unit.btr_name, 0)) != -1) {
		read_setting(s, HCI_CMD_READ_SCAN_ENABLE, &enabled, sizeof(enabled));
		read_setting(s, HCI_CMD_READ_LOCAL_NAME, name, HCI_UNIT_NAME_SIZE);
		close(s);
		clean_name(name);
	}
	printf("state:         active\npaired:        %zu\n", ndevices);
	printf("\ncontroller:    %s\n", unit.btr_name);
	printf("  state:       %s\n", on ? "on"
	    : (unit.btr_flags & BTF_INIT) != 0 ? "initializing" : "off");
	if (on)
		printf("  address:     %s\n", bt_ntoa(&unit.btr_bdaddr, NULL));
	if (name[0] != '\0')
		printf("  name:        %s\n", name);
	printf("  powered:     %s\n", on ? "on" : "off");
	printf("  discoverable: %s\n",
	    (enabled & HCI_INQUIRY_SCAN_ENABLE) != 0 ? "on" : "off");
	return EXIT_SUCCESS;
}

static const char *
profiles(const struct device *d)
{
	switch (d->services) {
	case SERVICE_HID: return "HID";
	case SERVICE_AUDIO: return "A2DP";
	case SERVICE_HID | SERVICE_AUDIO: return "HID,A2DP";
	default: return "-";
	}
}

static int
list(void)
{
	if (ndevices == 0) {
		printf("no paired devices\n");
		return EXIT_SUCCESS;
	}
	printf("%-24s %-24s %-6s %-8s %-4s %-12s %s\n", "ADDRESS", "NAME",
	    "CLASS", "LINK", "AUTO", "STATE", "PROFILES");
	for (size_t i = 0; i < ndevices; i++)
		printf("%-24s %-24.24s %06x %-8s %-4s %-12s %s\n",
		    bt_ntoa(&devices[i].addr, NULL),
		    devices[i].name[0] != '\0' ? devices[i].name : "-",
		    devices[i].class, "BR/EDR",
		    devices[i].autoconnect ? "yes" : "no",
		    is_connected(&devices[i]) ? "connected" : "disconnected",
		    profiles(&devices[i]));
	return EXIT_SUCCESS;
}

static int
show(const bdaddr_t *addr)
{
	struct device probe, *d = find_device(addr);
	bool paired = d != NULL;

	if (d == NULL) {
		memset(&probe, 0, sizeof(probe));
		bdaddr_copy(&probe.addr, addr);
		recall_seen(&probe);
		d = &probe;
	}
	printf("%s\n", bt_ntoa(addr, NULL));
	printf("  name:        %s\n", d->name[0] != '\0' ? d->name : "-");
	printf("  class:       %06x %s\n", d->class, kind_name(d->class));
	printf("  paired:      %s\n", paired ? "yes" : "no");
	printf("  state:       %s\n", paired && is_connected(d) ? "connected" : "disconnected");
	printf("  profiles:    %s\n", profiles(d));
	return EXIT_SUCCESS;
}

/* ---- pairing ---- */

/* Hands bthcid(8) the PIN for a device and waits until it has it.
   btpin(1) does the same, but nothing tells whether the PIN arrived, and
   bthcid misses the next one: it frees a client that hung up without taking
   it off its event list, and then never hears one on the same descriptor.
   A fresh bthcid has no such leftovers, and it keeps the link keys in a
   file, so starting it anew costs nothing. */
static bool
offer_pin(const bdaddr_t *addr, const char *pin)
{
	bthcid_pin_response_t answer;
	struct sockaddr_un sa;
	struct pollfd p;
	bool taken = false;
	pid_t pid;
	int i;

	for (i = 0; i < 20 && (pid = daemon_pid("bthcid")) != 0; i++) {
		kill(pid, i < 10 ? SIGTERM : SIGKILL);
		usleep(100000);
	}
	run("/usr/sbin/bthcid", NULL);

	memset(&answer, 0, sizeof(answer));
	bdaddr_copy(&answer.laddr, &unit.btr_bdaddr);
	bdaddr_copy(&answer.raddr, addr);
	memcpy(answer.pin, pin, strnlen(pin, HCI_PIN_SIZE));
	memset(&sa, 0, sizeof(sa));
	sa.sun_len = sizeof(sa);
	sa.sun_family = AF_LOCAL;
	strlcpy(sa.sun_path, BTHCID_SOCKET_NAME, sizeof(sa.sun_path));

	/* It goes into the background before it listens. */
	for (i = 0; i < 30; i++) {
		p.fd = socket(PF_LOCAL, SOCK_STREAM, 0);
		p.events = POLLIN;
		if (p.fd == -1)
			return false;
		if (connect(p.fd, (struct sockaddr *)&sa, sizeof(sa)) == 0) {
			/* It hangs up once it has read the PIN and the end. */
			taken = send(p.fd, &answer, sizeof(answer), MSG_NOSIGNAL)
			        == sizeof(answer)
			    && shutdown(p.fd, SHUT_WR) == 0
			    && poll(&p, 1, 3000) == 1;
			close(p.fd);
			return taken;
		}
		close(p.fd);
		usleep(100000);
	}
	return false;
}

/* Pairs with a PIN known beforehand. Returns 0 or an errno value. */
static int
pair_with_pin(const bdaddr_t *addr, const char *pin)
{
	/* A key from before would be tried first, and a device that was
	   reset or paired elsewhere since no longer knows it. */
	run("/usr/bin/btkey", "-c", "-a", bt_ntoa(addr, NULL), "-d",
	    unit.btr_name, NULL);
	if (!offer_pin(addr, pin))
		errx(EXIT_FAILURE, "pair: the PIN service (bthcid) does not answer");
	return reach(addr, true);
}

static int
finish_pairing(struct device *new)
{
	struct device *d;
	const char *why;

	new->services = query_services(&new->addr);
	/* Keyboards and mice are expected to come back by themselves. */
	new->autoconnect = (new->services & SERVICE_HID) != 0;
	d = add_device(&new->addr);
	*d = *new;
	save_devices();
	if (d->services != 0 && (why = connect_device(d, true)) != NULL)
		fprintf(stderr, "bluetooth: paired, not connected: %s\n", why);
	printf("paired with %s\n", bt_ntoa(&d->addr, NULL));
	return EXIT_SUCCESS;
}

static int
pair(const bdaddr_t *addr)
{
	struct device new;
	int error;

	need_root("pair");
	need_unit("pair", true);
	memset(&new, 0, sizeof(new));
	bdaddr_copy(&new.addr, addr);
	recall_seen(&new);

	if (is_keyboard(new.class)) {
		/* The user types this on the keyboard; "confirm" with the same
		   digits then runs the pairing. */
		printf("address=%s method=passkey-display passkey=%04u expires=%d\n",
		    bt_ntoa(addr, NULL), arc4random_uniform(10000), PIN_SECONDS);
		return EXIT_NEEDS_ANSWER;
	}
	/* What has no keys nearly always has the PIN 0000. */
	if ((error = pair_with_pin(addr, "0000")) == 0)
		return finish_pairing(&new);
	if (error == EHOSTDOWN || error == EHOSTUNREACH || error == ETIMEDOUT)
		errx(EXIT_FAILURE, "pair: %s", reason(error));
	printf("address=%s method=pin passkey= expires=%d\n",
	    bt_ntoa(addr, NULL), PIN_SECONDS);
	return EXIT_NEEDS_ANSWER;
}

static int
confirm(const bdaddr_t *addr, const char *answer)
{
	struct device new;
	int error;

	if (strcmp(answer, "no") == 0)
		return EXIT_SUCCESS;	/* nothing is under way yet */
	need_root("confirm");
	need_unit("confirm", true);
	if (answer[0] == '\0' || strlen(answer) > HCI_PIN_SIZE)
		errx(EXIT_FAILURE, "confirm: a PIN has 1 to %d characters", HCI_PIN_SIZE);
	memset(&new, 0, sizeof(new));
	bdaddr_copy(&new.addr, addr);
	recall_seen(&new);
	if ((error = pair_with_pin(addr, answer)) != 0)
		errx(EXIT_FAILURE, "confirm: %s", reason(error));
	return finish_pairing(&new);
}

/* ---- the verbs ---- */

static bool
on_or_off(const char *text)
{
	if (strcmp(text, "on") == 0)
		return true;
	if (strcmp(text, "off") == 0)
		return false;
	usage();
}

/* Turning the controller off detaches what hangs on it, so turning it on
   brings the keyboards and mice back. */
static int
power(bool on, const char *verb)
{
	need_root(verb);
	need_unit(verb, false);
	if (!on) {
		for (size_t i = 0; i < ndevices; i++)
			stop_audio_of(&devices[i].addr);
		return run("/usr/sbin/btconfig", unit.btr_name, "down", NULL) == 0
		    ? EXIT_SUCCESS : EXIT_FAILURE;
	}
	if (!power_on())
		errx(EXIT_FAILURE, "%s: the Bluetooth controller did not start; "
		    "it may need a firmware that NetBSD cannot load", verb);
	for (size_t i = 0; i < ndevices; i++) {
		char hid[DEVNAME_SIZE];

		find_hid(&devices[i].addr, hid, sizeof(hid));
		if (devices[i].autoconnect && (devices[i].services & SERVICE_HID) != 0
		    && hid[0] == '\0')
			attach_hid(&devices[i], false);
	}
	return EXIT_SUCCESS;
}

int
main(int argc, char *argv[])
{
	const char *verb = argc > 1 ? argv[1] : "", *why;
	struct device *d;
	bdaddr_t addr;

	setprogname("bluetooth");
	load_devices();

	if (strcmp(verb, "status") == 0 && argc == 2)
		return status();
	if (strcmp(verb, "list") == 0 && argc == 2)
		return list();
	if (strcmp(verb, "scan") == 0 && (argc == 2
	    || (argc == 4 && strcmp(argv[2], "-t") == 0))) {
		int seconds = argc == 4 ? atoi(argv[3]) : 10;
		return scan(MAX(1, MIN(seconds, 60)));
	}
	if (strcmp(verb, "start") == 0 && argc == 2) {
		/* At boot: a computer without a controller is no error. */
		if (!find_unit())
			return EXIT_SUCCESS;
		return power(true, verb);
	}
	if (strcmp(verb, "power") == 0 && argc == 3)
		return power(on_or_off(argv[2]), verb);
	if (strcmp(verb, "discoverable") == 0 && argc == 3) {
		need_root(verb);
		need_unit(verb, true);
		return run("/usr/sbin/btconfig", unit.btr_name,
		    on_or_off(argv[2]) ? "iscan" : "-iscan", NULL) == 0
		    ? EXIT_SUCCESS : EXIT_FAILURE;
	}

	if (argc < 3)
		usage();
	if (!parse_address(argv[2], &addr))
		errx(EXIT_FAILURE, "%s: not a Bluetooth address: %s", verb, argv[2]);
	if (strcmp(verb, "device") == 0 && argc == 3)
		return show(&addr);
	if (strcmp(verb, "pair") == 0
	    && (argc == 3 || (argc == 4 && strcmp(argv[3], "--no-prompt") == 0)))
		return pair(&addr);
	if (strcmp(verb, "confirm") == 0 && argc == 4)
		return confirm(&addr, argv[3]);

	if (strcmp(verb, "connect") != 0 && strcmp(verb, "disconnect") != 0
	    && strcmp(verb, "unpair") != 0 && strcmp(verb, "autoconnect") != 0)
		usage();
	need_root(verb);
	if ((d = find_device(&addr)) == NULL)
		errx(EXIT_FAILURE, "%s: not paired with %s", verb, argv[2]);

	if (strcmp(verb, "connect") == 0 && argc == 3) {
		need_unit(verb, true);
		if ((why = connect_device(d, false)) != NULL)
			errx(EXIT_FAILURE, "connect: %s", why);
		return EXIT_SUCCESS;
	}
	if (strcmp(verb, "disconnect") == 0 && argc == 3) {
		need_unit(verb, false);
		disconnect_device(d);
		return EXIT_SUCCESS;
	}
	if (strcmp(verb, "unpair") == 0 && argc == 3) {
		if (find_unit()) {
			disconnect_device(d);
			run("/usr/bin/btkey", "-c", "-a", argv[2], "-d",
			    unit.btr_name, NULL);
		}
		*d = devices[--ndevices];
		save_devices();
		return EXIT_SUCCESS;
	}
	if (strcmp(verb, "autoconnect") == 0 && argc == 4) {
		if ((d->services & SERVICE_HID) == 0)
			errx(EXIT_FAILURE, "autoconnect: only keyboards and mice "
			    "connect by themselves");
		d->autoconnect = on_or_off(argv[3]);
		save_devices();
		return EXIT_SUCCESS;
	}
	usage();
}
