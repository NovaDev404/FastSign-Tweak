MODULES = jailed
include $(THEOS)/makefiles/common.mk

TARGET = iphone:clang:latest:17.0
ARCHS = arm64

TWEAK_NAME = FastSignDNS
DISPLAY_NAME = FastSign NexRevokeDNS
BUNDLE_ID = dev.fastsign.app

FastSignDNS_FILES = Tweak.xm DNSConfiguration.m DNSClient.m DNSUI.m InstallHooks.m
FastSignDNS_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations
FastSignDNS_FRAMEWORKS = Foundation UIKit
FastSignDNS_IPA ?= $(TARGET_IPA)

OUTPUT_NAME = FastSign-NexRevokeDNS.ipa

include $(THEOS_MAKE_PATH)/tweak.mk
