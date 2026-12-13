#
#	This file is part of the OrangeFox Recovery Project
#	Copyright (C) 2024-2026 The OrangeFox Recovery Project
#
#	OrangeFox is free software: you can redistribute it and/or modify
#	it under the terms of the GNU General Public License as published by
#	the Free Software Foundation, either version 3 of the License, or
#	(at your option) any later version.
#
#	OrangeFox is distributed in the hope that it will be useful,
#	but WITHOUT ANY WARRANTY; without even the implied warranty of
#	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
#	GNU General Public License for more details.
#
#	You should have received a copy of the GNU General Public License
#	along with OrangeFox.
#

FDEVICE="bronco"

fox_get_target_device() {
local chkdev=$(echo "$BASH_SOURCE" | grep -w $FDEVICE)
   if [ -n "$chkdev" ]; then
      FOX_BUILD_DEVICE="$FDEVICE"
   else
      chkdev=$(set | grep BASH_ARGV | grep -w $FDEVICE)
      [ -n "$chkdev" ] && FOX_BUILD_DEVICE="$FDEVICE"
   fi
}

if [ -z "$1" -a -z "$FOX_BUILD_DEVICE" ]; then
   fox_get_target_device
fi

if [ "$1" = "$FDEVICE" -o "$FOX_BUILD_DEVICE" = "$FDEVICE" ]; then
	export LC_ALL="C"
	export ALLOW_MISSING_DEPENDENCIES=true
	export FOX_AB_DEVICE=1
	export FOX_VIRTUAL_AB_DEVICE=1
	export FOX_VANILLA_BUILD=1
	export FOX_USE_BASH_SHELL=1
	export FOX_USE_SED_BINARY=1
	export FOX_USE_TAR_BINARY=1
	export FOX_ENABLE_APP_MANAGER=1
	# FOX_USE_NANO_EDITOR is obsolete in fox_16.0-new (nano built by default).
	# Exported (not just BoardConfig) so Soong's libguitwrp sees -DOF_ENABLE_WLAN.
	export OF_ENABLE_WLAN=1
	# Deliberately NOT OF_ADVANCED_SECURITY: it disables adb/MTP at boot
	# until toggled in the UI. This tree ships Beta-style USB behaviour.
	# FOX_BUILD_TYPE=Beta labels the build without triggering the
	# Stable -> OF_ADVANCED_SECURITY path in orangefox.mk.
	export FOX_BUILD_TYPE=Beta
	# Root Manager (KernelSU family) menu entries. bronco qualifies:
	# Virtual A/B + GKI 5.10 kernel (orangefox.mk enforces both).
	export FOX_ENABLE_KERNELSU_SUPPORT=1
	export FOX_ENABLE_KERNELSU_NEXT_SUPPORT=1
	export FOX_ENABLE_SUKISU_SUPPORT=1
	# Web dashboard bundle served by the WLAN HTTP API (OF_ENABLE_WLAN).
	export FOX_REMOTE_DASHBOARD=1
	# FOX_BROWSER_ADDON deliberately off: verifier-only upstream, no
	# launchable browser in fox_16.0-new.
fi
