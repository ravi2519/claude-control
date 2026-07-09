APP_NAME   = ClaudeControl
BUNDLE_ID  = dev.rranjan.claudecontrol
INSTALL_DIR = $(HOME)/Applications

.PHONY: build run install clean kill

define INFO_PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>      <string>ClaudeControl</string>
    <key>CFBundleIdentifier</key>     <string>dev.rranjan.claudecontrol</string>
    <key>CFBundleName</key>           <string>ClaudeControl</string>
    <key>CFBundleVersion</key>        <string>1.0</string>
    <key>LSUIElement</key>            <true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key><true/>
    <key>NSUserNotificationUsageDescription</key><string>ClaudeControl notifies you when Claude needs your input.</string>
    <key>CFBundleIconFile</key>               <string>AppIcon</string>
</dict>
</plist>
endef
export INFO_PLIST

# ── Build ──────────────────────────────────────────────────────────────────────
build:
	swift build -c release 2>&1

# ── Run directly (no bundle, useful during dev) ───────────────────────────────
run: build
	@pkill -x $(APP_NAME) 2>/dev/null || true
	.build/release/$(APP_NAME) &

# ── Install as a proper .app bundle (LaunchAgent handles restart) ─────────────
install: build
	@echo "Installing $(APP_NAME).app → $(INSTALL_DIR)"
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@sleep 0.3
	@rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	@mkdir -p "$(INSTALL_DIR)/$(APP_NAME).app/Contents/MacOS"
	@cp .build/release/$(APP_NAME) "$(INSTALL_DIR)/$(APP_NAME).app/Contents/MacOS/"
	@echo "$$INFO_PLIST" > "$(INSTALL_DIR)/$(APP_NAME).app/Contents/Info.plist"
	@mkdir -p "$(INSTALL_DIR)/$(APP_NAME).app/Contents/Resources"
	@swift Scripts/make_icon.swift
	@cp AppIcon.icns "$(INSTALL_DIR)/$(APP_NAME).app/Contents/Resources/"
	@rm -f AppIcon.icns
	@codesign --sign - --force --deep "$(INSTALL_DIR)/$(APP_NAME).app" 2>/dev/null && echo "Signed (ad-hoc)" || echo "Warning: codesign failed"
	@open "$(INSTALL_DIR)/$(APP_NAME).app"
	@echo "Done – $(APP_NAME) relaunched."

# ── Kill running instance ─────────────────────────────────────────────────────
kill:
	@pkill -x $(APP_NAME) 2>/dev/null && echo "Stopped." || echo "Not running."

# ── Clean build artifacts ─────────────────────────────────────────────────────
clean:
	rm -rf .build
