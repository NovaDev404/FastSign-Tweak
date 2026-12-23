TARGET := iphone:clang:latest:17.0
ARCHS := arm64
MODULES = jailed

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FastSignDNS
DISPLAY_NAME = FastSign NexRevokeDNS
BUNDLE_ID = dev.fastsign.app

# The CI runner/local build host does not have an Apple signing identity by default.
# Produce an injected, unsigned IPA; override with CODESIGN_IPA=1 and PROFILE=... to sign.
CODESIGN_IPA ?= 0
EMBED_PROFILE ?= 0

FastSignDNS_FILES = Tweak.xm DNSConfiguration.m DNSClient.m DNSUI.m InstallHooks.m InstallRunHook.S
FastSignDNS_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations
FastSignDNS_FRAMEWORKS = Foundation UIKit
FastSignDNS_IPA ?= $(TARGET_IPA)

OUTPUT_NAME = FastSign-NexRevokeDNS.ipa

include $(THEOS_MAKE_PATH)/tweak.mk
