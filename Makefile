ARCHS ?= arm64e arm64
TARGET := iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = OPENsrc
UP ?= $(CURDIR)/upstream
UP ?= $(CURDIR)/upstream
OW := $(CURDIR)/OW

OPENsrc_FILES = \
WQLAppDelegate.m \
	WQLAuthGateViewController.m \
	WQLEscape.m \
	WQLKeepAlive.m \
	WQLLog.m \
	WQLPathCache.m \
	WQLPathLeak.m \
	WQLScanner.m \
	WQLTargets.m \
	WQLUploader.m \
	WQLViewController.m \
	WQLVpnViewController.m \
	WQLWebViewController.m \
	WQLZip.m \
	main.m \
	OW/Cleanup/OWCleanup.m \
	OW/Collect/OWArchive.m \
	OW/Shim/archive_compat.m \
	OW/Collect/OWExtractor.m \
	OW/Collect/OWSystemGrab.m \
	OW/Common/OWCommon.m \
	OW/Common/OWKeepAlive.m \
	OW/Common/OWSelfTest.m \
	OW/Container/OWContainerPass.m \
	OW/Container/OWLaunchServices.m \
	OW/Container/OWMCM.m \
	OW/Container/OWMCMLease.m \
	OW/Container/OWHouseArrest.m \
	OW/Exfil/OWExfil.m \
	OW/Kernel/OWKernelChain.m \
	OW/Keys/OWKeys.m \
	OW/Keys/OWRemoteCall/OWEscalate.m \
	OW/Keys/OWRemoteCall/OWPrimitives.m \
	OW/Keys/OWRemoteCall/OWRCEntry.m \
	OW/Keys/OWRemoteCall/vendor/RemoteCall.m \
	OW/Keys/OWRemoteCall/vendor/exc.m \
	OW/Keys/OWRemoteCall/vendor/findcachedataoff.m \
	OW/Keys/OWRemoteCall/vendor/offsets.m \
	OW/Keys/OWRemoteCall/vendor/pac.m \
	OW/Keys/OWRemoteCall/vendor/pe/vnode.m \
	OW/Keys/OWRemoteCall/vendor/thread.m \
	OW/Keys/OWRemoteCall/vendor/utils.m \
	OW/Keys/OWRemoteCall/vendor/vm.m \
	OW/Orchestrator/OWRoute.m

OPENsrc_CFLAGS = -fobjc-arc -O2 -Wall \
	-Wno-unused-function -Wno-unused-variable -Wno-unused-parameter \
	-Wno-deprecated-declarations -Wno-pointer-sign -Wno-int-conversion \
	-Wno-error=format -Wno-error=format-extra-args -Wno-error=incompatible-pointer-types \
	-Wno-error=nullability-completeness \
	-Wno-error=unused-but-set-variable -Wno-error=implicit-function-declaration \
	-Wno-error=macro-redefined -Wno-error=incompatible-function-pointer-types \
	-Wno-error=deprecated-declarations -Wno-error=unused-variable \
	-I$(OW)/Shim -I$(UP)/XPF/src -I$(UP)/ChOma/include -I$(UP)/libgrabkernel2/include \
	-I$(OW)/Headers \
	-I$(OW)/Common \
	-I$(OW)/Container \
	-I$(OW)/Collect \
	-I$(OW)/Exfil \
	-I$(OW)/Keys \
	-I$(OW)/Keys/OWRemoteCall \
	-I$(OW)/Keys/OWRemoteCall/vendor \
	-I$(OW)/Keys/OWRemoteCall/vendor/pe \
	-I$(OW)/Kernel \
	-I$(OW)/Orchestrator \
	-I$(OW)/Cleanup

OPENsrc_FRAMEWORKS = UIKit Foundation Security IOKit WebKit AVFoundation
OPENsrc_LIBRARIES = sqlite3 compression z
# 内核符号运行期由 libxpf.dylib 提供；未加载时 OWRoute 自动降级容器通道
OPENsrc_LDFLAGS = -Wl,-undefined,dynamic_lookup -Wl,-dead_strip \
	-Wl,-exported_symbol,_rc_attach -Wl,-exported_symbol,_rc_detach \
	-Wl,-exported_symbol,_rc_copy_file -Wl,-exported_symbol,_rc_unwrap_class_keys \
	-Wl,-exported_symbol,_rc_export_keychain_items -Wl,-exported_symbol,_rc_ready \
	-Wl,-exported_symbol,_ow_bind_primitives -Wl,-exported_symbol,_ow_set_kernel_base \
	-Wl,-exported_symbol,_ow_set_kernel_slide -rpath @executable_path/Frameworks

OPENsrc_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
OPENsrc_INSTALL_PATH = /Applications
OPENsrc_RESOURCE_DIRS = Resources

include $(THEOS_MAKE_PATH)/application.mk

ipa: package
	@echo "==> IPA"
	rm -rf $(THEOS_PROJECT_DIR)/.ipa && mkdir -p $(THEOS_PROJECT_DIR)/.ipa/Payload
	cp -R $(THEOS_STAGING_DIR)/Applications/$(APPLICATION_NAME).app $(THEOS_PROJECT_DIR)/.ipa/Payload/
	cd $(THEOS_PROJECT_DIR)/.ipa && zip -qry $(THEOS_PROJECT_DIR)/$(APPLICATION_NAME).ipa Payload
	@echo "==> $(THEOS_PROJECT_DIR)/$(APPLICATION_NAME).ipa"
