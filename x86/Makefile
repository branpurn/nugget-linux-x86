# Nugget Linux x86: 1.44 MB floppy for QEMU 486 and the ThinkPad 755C.
#   make -C x86 floppy   bootable 1474560-byte image
#   make -C x86 test     QEMU 486 serial + screenshot smoke test
#   make -C x86 budget   size gate (fails if the image is over 1.44 MB)
#   make -C x86 clean
ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
X86  := $(ROOT)/x86
IMAGE ?= nugget-x86-build
DOCKER ?= docker
CACHE ?= $(X86)/build/cache

.PHONY: image floppy test budget clean

HAVE_DOCKER := $(shell command -v $(DOCKER) 2>/dev/null)

image:
	$(DOCKER) build -t $(IMAGE) -f $(X86)/Dockerfile $(X86)

RUN = $(DOCKER) run --rm \
	-v $(ROOT):/nugget \
	-v $(CACHE):/cache \
	-w /nugget \
	$(IMAGE)

# `test` rebuilds the floppy only when the image is missing, so CI can
# run floppy → budget → test without compiling the kernel twice.
ifeq ($(HAVE_DOCKER),)
floppy:
	$(X86)/scripts/build.sh

test:
	@test -f $(X86)/build/nugget-x86-1440.img || $(MAKE) floppy
	ROOT=$(ROOT) BUILD=$(X86)/build $(X86)/scripts/qemu-smoke.sh

budget:
	ROOT=$(ROOT) BUILD=$(X86)/build $(X86)/scripts/budget.sh
else
floppy: image
	mkdir -p $(CACHE)
	$(RUN) /nugget/x86/scripts/build.sh

test:
	@test -f $(X86)/build/nugget-x86-1440.img || $(MAKE) floppy
	$(RUN) /nugget/x86/scripts/qemu-smoke.sh

budget:
	@test -f $(X86)/build/nugget-x86-1440.img || $(MAKE) floppy
	$(RUN) /nugget/x86/scripts/budget.sh
endif

clean:
	rm -rf $(X86)/build
