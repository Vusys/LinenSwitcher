THEOS ?= $(HOME)/theos

TARGET = iphone:6.1:6.0
ARCHS = armv7
THEOS_BUILD_DIR = debs
GO_EASY_ON_ME = 1

# Each `make package` takes the next build number. It goes on the package (0.3-12) and in the settings pane.
# GitHub builds (CI) use the committed number as it is.
ifndef LS_BUILD
export LS_BUILD := $(shell sh stamp.sh $(if $(CI),,$(if $(filter package,$(MAKECMDGOALS)),next)))
endif
PACKAGE_VERSION = $(THEOS_PACKAGE_BASE_VERSION)-$(LS_BUILD)

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LinenSwitcher

LinenSwitcher_FILES = Tweak.x LSSwitcher.m LSCardView.m LSThumbnail.m
LinenSwitcher_CFLAGS = -fobjc-arc -DLS_DEBUG=$(or $(LS_DEBUG),0)
LinenSwitcher_FRAMEWORKS = UIKit QuartzCore CoreGraphics ImageIO

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
