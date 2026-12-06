export THEOS ?= $(HOME)/theos

TARGET := iphone:clang:6.1:6.0
ARCHS := armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ShuraimsLink

ShuraimsLink_FILES = \
	main.m \
	RoyalTheme.m \
	RoyalIcon.m \
	RoyalDock.m \
	RoyalDisplayPopup.m \
	IPSOverviewVC.m \
	IPSTheme.m \
	IPSHubClient.m \
	IPSLauncherViewController.m \
	IPSViewController.m \
	IPSSettingsPanel.m \
	IPSDiscovery.m \
	IPSCrypto.m \
	IPSLZ4.c \
	StreamClient.m \
	TurboDecoder.m \
	IPSGLCanvas.m \
	IPSVideoToolboxProbe.m \
	IPSControlDeckVC.m \
	IPSSystemDashboardVC.m \
	IPSDevHubVC.m \
	IPSTerminalVC.m \
	IPSInputVC.m \
	IPSCameraVC.m \
	IPSNetLabVC.m \
	IPSCalculatorVC.m \
	IPSPomodoroVC.m \
	IPSSpotifyVC.m

ShuraimsLink_FRAMEWORKS = UIKit CoreGraphics QuartzCore OpenGLES Security AVFoundation CoreMedia CoreVideo AudioToolbox
ShuraimsLink_PRIVATE_FRAMEWORKS =

ShuraimsLink_CFLAGS = -fno-objc-arc -Wno-deprecated-declarations -O3 \
                    -Ivendor/libjpeg-turbo/include

LD_CLASSIC := $(shell xcrun -f ld-classic 2>/dev/null)

ShuraimsLink_LDFLAGS = -Lvendor/libjpeg-turbo/lib -ljpeg -lz
ifneq ($(LD_CLASSIC),)
ShuraimsLink_LDFLAGS += -fuse-ld=$(LD_CLASSIC)
endif

include $(THEOS_MAKE_PATH)/application.mk

after-install::
	install.exec "uicache; killall -9 SpringBoard"
