#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <unistd.h>

static int tty = -1;

static void say(const char *fmt, long a, long b)
{
	char buf[192];
	int n = snprintf(buf, sizeof(buf), "<3>Y700: ");
	n += snprintf(buf + n, sizeof(buf) - n, fmt, a, b);
	if (tty < 0)
		tty = open("/dev/ttyGS0", O_WRONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
	if (tty >= 0 && write(tty, buf, n) < 0) {
		close(tty); tty = -1;
	}
	int fd = open("/dev/kmsg", O_WRONLY);
	if (fd >= 0) {
		if (write(fd, buf, n) < 0) { close(fd); return; }
		close(fd);
	}
}

static void mkdir_p(const char *p, mode_t m)
{
	char buf[256];
	snprintf(buf, sizeof(buf), "%s", p);
	for (char *q = buf + 1; *q; q++) {
		if (*q != '/')
			continue;
		*q = 0;
		mkdir(buf, m);
		*q = '/';
	}
	mkdir(buf, m);
}

static int wf(const char *path, const char *val)
{
	int fd = open(path, O_WRONLY);
	if (fd < 0)
		return -1;
	ssize_t n = write(fd, val, strlen(val));
	close(fd);
	return n == (ssize_t)strlen(val) ? 0 : -1;
}

static int gadget(void)
{
	char udc[256] = {0};
	DIR *d;
	struct dirent *e;

	d = opendir("/sys/class/udc");
	if (!d)
		return 0;
	while ((e = readdir(d))) {
		if (e->d_name[0] != '.') {
			snprintf(udc, sizeof(udc), "%s", e->d_name);
			break;
		}
	}
	closedir(d);
	if (!udc[0])
		return 0;

	mkdir_p("/sys/kernel/config", 0755);
	mount("configfs", "/sys/kernel/config", "configfs", 0, 0);

	mkdir_p("/sys/kernel/config/usb_gadget/y700", 0755);
	wf("/sys/kernel/config/usb_gadget/y700/idVendor", "0x1d6b");
	wf("/sys/kernel/config/usb_gadget/y700/idProduct", "0x0104");
	mkdir_p("/sys/kernel/config/usb_gadget/y700/strings/0x409", 0755);
	char cmd[4096];
	FILE *fp = fopen("/proc/cmdline", "r");
	if (fp) {
		if (fgets(cmd, sizeof(cmd), fp)) {
			char *id = strstr(cmd, "androidboot.serialno=");
			if (id) {
				id += strlen("androidboot.serialno=");
				id[strcspn(id, " \n")] = 0;
				wf("/sys/kernel/config/usb_gadget/y700/strings/0x409/serialnumber", id);
			}
		}
		fclose(fp);
	}
	wf("/sys/kernel/config/usb_gadget/y700/strings/0x409/manufacturer", "Y700");
	wf("/sys/kernel/config/usb_gadget/y700/strings/0x409/product", "y700");
	mkdir_p("/sys/kernel/config/usb_gadget/y700/configs/c.1", 0755);
	mkdir_p("/sys/kernel/config/usb_gadget/y700/configs/c.1/strings/0x409", 0755);
	wf("/sys/kernel/config/usb_gadget/y700/configs/c.1/strings/0x409/configuration", "acm");
	mkdir_p("/sys/kernel/config/usb_gadget/y700/functions/acm.usb0", 0755);
	if (symlink("/sys/kernel/config/usb_gadget/y700/functions/acm.usb0",
		"/sys/kernel/config/usb_gadget/y700/configs/c.1/acm.usb0") < 0 && errno != EEXIST)
		return 0;

	return wf("/sys/kernel/config/usb_gadget/y700/UDC", udc) == 0;
}

#include "ota.h"
int main(void)
{
	if (getpid() != 1)
		return 1;
	mkdir_p("/dev", 0755);
	mkdir_p("/proc", 0755);
	mkdir_p("/sys", 0755);
	mkdir_p("/newroot", 0755);
	mount("devtmpfs", "/dev", "devtmpfs", 0, 0);
	mount("proc", "/proc", "proc", 0, 0);
	mount("sysfs", "/sys", "sysfs", 0, 0);

	/* Only bind an already present controller. Coldplug and late attach
	 * are handled by udev after switch_root. Never wait for a host. */
	int bound = gadget();
	say("init start gadget_ok=%ld waiting root", bound, 0);

	/* Only storage can delay normal boot. */
	long i;
	for (i = 0; i < 240; i++) {
		if (access("/dev/sda18", F_OK) == 0)
			break;
		if (!bound && i)
			bound = gadget();
		if (i % 5 == 0)
			say("waiting sda18 tick %ld", i, 0);
		sleep(1);
	}

	int rc = -1;
	if (i < 240) {
		rc = mount("/dev/sda18", "/newroot", "ext4", 0, "");
		say("mount sda18 rc=%ld errno=%ld", rc, rc ? errno : 0);
	} else {
		say("sda18 never appeared", 0, 0);
	}

	if (rc == 0 && access("/newroot/sbin/init", F_OK) == 0) {
		int ota = prepare_ota();
		say("switching root ota=%ld", ota, 0);
		/* Make the userdata mount the namespace root for CLONE_NEWUSER. */
		if (mount("/dev", "/newroot/dev", 0, MS_MOVE, 0) ||
		    (!ota && mount("/proc", "/newroot/proc", 0, MS_MOVE, 0)) ||
		    mount("/sys", "/newroot/sys", 0, MS_MOVE, 0) ||
		    chdir("/newroot") || mount(".", "/", 0, MS_MOVE, 0) ||
		    chroot(".") || chdir("/")) {
			say("switch_root failed errno=%ld", errno, 0);
			goto rescue;
		}
		char *argv[] = { "/sbin/init", NULL };
		char *envp[] = { "HOME=/", "TERM=linux",
				 "PATH=/sbin:/usr/sbin:/bin:/usr/bin", NULL };
		execve("/sbin/init", argv, envp);
		say("execve failed errno=%ld", errno, 0);
	} else {
		say("rootfs not usable, staying in initramfs", 0, 0);
	}

rescue:
	/* 兜底：留在 initramfs 里当个哑巴心跳，方便判断内核没死 */
	for (long n = 0;; n++) {
		if (!bound)
			bound = gadget();
		say("alive %ld gadget_ok=%ld", n, bound);
		sleep(2);
	}
}
