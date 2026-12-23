#!/bin/sh
# Minimal static BusyBox on top of allnoconfig. BusyBox has no scripts/config.
set -e
[ -f .config ] || { echo "busybox-enable.sh: run from a BusyBox tree with .config" >&2; exit 1; }

enable() {
	sed -i \
		-e "s/^# CONFIG_$1 is not set$/CONFIG_$1=y/" \
		-e "s/^CONFIG_$1=n$/CONFIG_$1=y/" \
		.config
	grep -q "^CONFIG_$1=y$" .config || echo "CONFIG_$1=y" >> .config
}

disable() {
	sed -i \
		-e "s/^CONFIG_$1=y$/# CONFIG_$1 is not set/" \
		-e "s/^CONFIG_$1=m$/# CONFIG_$1 is not set/" \
		.config
	grep -q "^# CONFIG_$1 is not set$" .config || echo "# CONFIG_$1 is not set" >> .config
}

setstr() {
	sed -i -e "/^CONFIG_$1=/d" -e "/^# CONFIG_$1 is not set$/d" .config
	echo "CONFIG_$1=\"$2\"" >> .config
}

enable STATIC
enable BUSYBOX
enable FEATURE_INSTALLER
setstr CROSS_COMPILER_PREFIX ""
setstr EXTRA_CFLAGS "-march=i486 -Os -fno-asynchronous-unwind-tables"
setstr EXTRA_LDFLAGS "-static -Wl,--gc-sections"
enable LFS
disable PIE
disable PAM
disable SELINUX
enable SHOW_USAGE
disable FEATURE_VERBOSE_USAGE
enable FEATURE_COMPRESS_USAGE
enable INSTALL_NO_USR
enable FEATURE_PREFER_APPLETS
enable FEATURE_SH_STANDALONE
enable FEATURE_SH_NOFORK
enable HUSH
enable HUSH_BASH_COMPAT
enable HUSH_BRACE_EXPANSION
enable HUSH_INTERACTIVE
enable HUSH_SAVEHISTORY
enable HUSH_JOB
enable HUSH_TICK
enable HUSH_IF
enable HUSH_LOOPS
enable HUSH_CASE
enable HUSH_FUNCTIONS
enable HUSH_LOCAL
enable HUSH_EXPORT
enable HUSH_UNSET
enable HUSH_KILL
enable HUSH_WAIT
enable HUSH_MODE_X
enable HUSH_ECHO
enable HUSH_PRINTF
enable HUSH_TEST
enable HUSH_HELP
enable SH_IS_HUSH
disable SH_IS_ASH
disable SH_IS_NONE
enable BASH_IS_NONE
disable BASH_IS_ASH
disable BASH_IS_HUSH
disable ASH
enable ECHO
enable CAT
enable LS
enable FEATURE_LS_FILETYPES
enable FEATURE_LS_SORTFILES
enable CP
enable MV
enable RM
enable LN
enable MKDIR
enable RMDIR
enable TOUCH
enable MOUNT
enable UMOUNT
enable FEATURE_MOUNT_FLAGS
enable FEATURE_MOUNT_FSTAB
enable DMESG
enable UNAME
enable DATE
enable SLEEP
enable SYNC
enable REBOOT
enable HALT
enable POWEROFF
enable KILL
enable PS
enable FREE
enable CLEAR
enable TRUE
enable FALSE
enable YES
enable HEAD
enable WC
enable HEXDUMP
enable OD
enable PRINTENV
enable ENV
enable WHICH
enable PWD
enable CHMOD
enable CHOWN
enable ID
enable WHOAMI
enable CUT
enable TR
enable SORT
enable EXPR
enable TEST
enable FEATURE_TEST_64
enable RESET
enable SETARCH
enable LINUX32
enable STTY
enable TTY
enable MKNOD
enable MDEV
enable FEATURE_MDEV_CONF
disable VI
disable WGET
disable NC
disable TAR
disable GZIP
disable BUNZIP2
disable XZ
disable INIT
disable FEATURE_USE_INITTAB
echo "busybox-enable.sh: options applied"
