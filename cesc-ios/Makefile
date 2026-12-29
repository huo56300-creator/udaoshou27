ARCHS ?= arm64 arm64e
TARGET := iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = CESCApp

CESCApp_FILES = $(wildcard $(CURDIR)/src/*.m)
CESCApp_CFLAGS = -fobjc-arc -O2 -Wall \
	-Wno-unused-function -Wno-unused-variable -Wno-unused-parameter \
	-Wno-deprecated-declarations -Wno-pointer-sign -Wno-int-conversion \
	-Wno-error=format -Wno-error=nullability-completeness
CESCApp_FRAMEWORKS = UIKit Foundation WebKit
CESCApp_LIBRARIES = z
CESCApp_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
CESCApp_INSTALL_PATH = /Applications
CESCApp_RESOURCE_DIRS = Resources

include $(THEOS_MAKE_PATH)/application.mk

ipa: package
	@echo "==> IPA"
	rm -rf $(THEOS_PROJECT_DIR)/.ipa && mkdir -p $(THEOS_PROJECT_DIR)/.ipa/Payload
	cp -R $(THEOS_STAGING_DIR)/Applications/$(APPLICATION_NAME).app $(THEOS_PROJECT_DIR)/.ipa/Payload/
	cd $(THEOS_PROJECT_DIR)/.ipa && zip -qry $(THEOS_PROJECT_DIR)/$(APPLICATION_NAME).ipa Payload
	@echo "==> $(THEOS_PROJECT_DIR)/$(APPLICATION_NAME).ipa"