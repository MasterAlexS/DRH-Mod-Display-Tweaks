package mods.display_tweaks;

import facade.DBFacade;
import lime.system.Display;
import lime.system.System;
import lime.ui.Window;
import openfl.display.Stage;
import openfl.display.StageDisplayState;
import openfl.events.Event;
import openfl.events.FullScreenEvent;
import openfl.events.KeyboardEvent;

class WindowManager {
	static inline final KEY_F11:UInt = 122;
	static inline final KEY_ENTER:UInt = 13;

	var facade:DBFacade;
	var stage:Stage;
	var settings:SettingsManager;

	var lastNonFullscreenMode:String = "windowed";
	var altEnterDown:Bool = false;
	var f11Down:Bool = false;
	var applyingMode:Bool = false;
	var useFullscreenForBorderless:Bool = false;

	var initialFullscreen:Bool = false;
	var initialBorderless:Bool = false;
	var initialX:Int = 0;
	var initialY:Int = 0;
	var initialW:Int = 1920;
	var initialH:Int = 1080;

	var appliedMode:String = "";
	var appliedMonitor:String = "";
	var appliedW:Int = 0;
	var appliedH:Int = 0;

	var verifyPending:Bool = false;
	var expectBorderless:Bool = false;
	var expectX:Int = 0;
	var expectY:Int = 0;
	var expectW:Int = 0;
	var expectH:Int = 0;

	public function new(facade:DBFacade, settings:SettingsManager) {
		this.facade = facade;
		this.stage = facade.stageRef;
		this.settings = settings;
		useFullscreenForBorderless = Sys.systemName() == "Linux";

		var win = stage != null ? stage.window : null;
		if (win != null) {
			initialFullscreen = win.fullscreen || stage.displayState != StageDisplayState.NORMAL;
			initialBorderless = win.borderless;
			initialX = win.x;
			initialY = win.y;
			initialW = win.width > 0 ? win.width : 1920;
			initialH = win.height > 0 ? win.height : 1080;
		}

		var initMode = settings.getDisplayMode();
		if (initMode != "fullscreen" && initMode != "default") {
			lastNonFullscreenMode = initMode;
		} else if (initMode == "default") {
			appliedMode = "default";
		}

		// High priority (2000) runs before DBFacade (0), ModContext (1000), and DRH-Mod-API (1001).
		// Register both capture (child focus such as hiddenFocusText) and target/bubble (when stage has focus).
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, true, 2000);
		stage.addEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false, 2000);
		stage.addEventListener(KeyboardEvent.KEY_UP, onKeyUp, true, 2000);
		stage.addEventListener(KeyboardEvent.KEY_UP, onKeyUp, false, 2000);
		stage.addEventListener(Event.DEACTIVATE, onStageDeactivate);
		stage.addEventListener(FullScreenEvent.FULL_SCREEN, onExternalFullScreen);
	}

	function onStageDeactivate(_:Event):Void {
		altEnterDown = false;
		f11Down = false;
	}

	function onExternalFullScreen(e:FullScreenEvent):Void {
		if (applyingMode) {
			return;
		}
		var currentMode = settings.getDisplayMode();
		var modeUsesOsFullscreen = currentMode == "fullscreen" || (currentMode == "borderless" && useFullscreenForBorderless);
		if (e.fullScreen) {
			if (modeUsesOsFullscreen || (currentMode == "default" && initialFullscreen)) {
				return;
			}
			if (currentMode != "default") {
				lastNonFullscreenMode = currentMode;
			}
			settings.setDisplayMode("fullscreen");
		} else if (modeUsesOsFullscreen) {
			settings.setDisplayMode(lastNonFullscreenMode);
		}
	}

	function onKeyUp(e:KeyboardEvent):Void {
		if (e.keyCode == KEY_ENTER) {
			altEnterDown = false;
		} else if (e.keyCode == KEY_F11) {
			f11Down = false;
		}
	}

	function onKeyDown(e:KeyboardEvent):Void {
		if (e.keyCode == KEY_F11 && !e.ctrlKey && !e.shiftKey) {
			e.stopImmediatePropagation();
			e.preventDefault();
			if (!f11Down) {
				f11Down = true;
				toggleFullscreen();
			}
			return;
		}

		if (e.keyCode == KEY_ENTER && e.altKey && !e.ctrlKey && !e.shiftKey) {
			e.stopImmediatePropagation();
			e.preventDefault();
			if (!altEnterDown) {
				altEnterDown = true;
				toggleFullscreen();
			}
		}
	}

	function toggleFullscreen():Void {
		var currentMode = settings.getDisplayMode();
		var win = stage != null ? stage.window : null;
		var inOsFullscreen = currentMode == "fullscreen"
			|| ((currentMode == "default" || (currentMode == "borderless" && useFullscreenForBorderless))
				&& win != null && win.fullscreen);
		if (currentMode == "borderless" && !useFullscreenForBorderless) {
			lastNonFullscreenMode = "borderless";
			settings.setDisplayMode("fullscreen");
		} else if (inOsFullscreen) {
			var fallbackMode = (useFullscreenForBorderless && lastNonFullscreenMode == "borderless") ? "windowed" : lastNonFullscreenMode;
			settings.setDisplayMode(fallbackMode);
		} else {
			if (currentMode != "default") {
				lastNonFullscreenMode = currentMode;
			}
			settings.setDisplayMode("fullscreen");
		}
	}

	inline function enterDesktopFullscreen(win:Window, desk:{x:Int, y:Int, width:Int, height:Int}, moveToMonitor:Bool):Void {
		// Leave OS fullscreen first when switching displays so SDL moves the window onto the target monitor.
		if (moveToMonitor) {
			if (stage.displayState != StageDisplayState.NORMAL) {
				stage.displayState = StageDisplayState.NORMAL;
			}
			if (win.fullscreen) {
				win.fullscreen = false;
			}
			if (win.maximized) {
				win.maximized = false;
			}
			win.move(desk.x + 64, desk.y + 64);
		}
		// Desktop fullscreen preserves exact monitor EDID timing, supports all aspect ratios
		// cleanly without GPU stretch, and avoids slow black-screen mode switches.
		if (win.borderless) {
			win.borderless = false;
		}
		if (win.maximized) {
			win.maximized = false;
		}
		if (stage.displayState != StageDisplayState.FULL_SCREEN_INTERACTIVE) {
			stage.displayState = StageDisplayState.FULL_SCREEN_INTERACTIVE;
		}
		if (!win.fullscreen) {
			win.fullscreen = true;
		}
	}

	public function applyWindowMode(mode:String, targetW:Int, targetH:Int, force:Bool = false):Void {
		if (stage == null) {
			return;
		}
		var win:Window = stage.window;
		if (win == null) {
			return;
		}

		if (mode != "fullscreen" && mode != "default") {
			lastNonFullscreenMode = mode;
		}

		var targetMonitor = settings.getMonitorId();
		var targetIdx = settings.getMonitorIndex();
		var curDisp = win.display;
		var targetDisp = resolveTargetDisplay(win, targetIdx);
		var monitorDiffers = (targetIdx >= 0 && targetDisp != null && (curDisp == null || curDisp.id != targetDisp.id));
		var monitorChanged = (appliedMonitor != targetMonitor) || monitorDiffers;

		var useDesktopFs = mode == "fullscreen" || (mode == "borderless" && useFullscreenForBorderless) || (mode == "default" && initialFullscreen);

		if (!force && !monitorChanged && appliedMode == mode && appliedW == targetW && appliedH == targetH) {
			if (useDesktopFs && win.fullscreen && !win.borderless) {
				return;
			}
			if (mode == "borderless" && !useFullscreenForBorderless && !win.fullscreen && win.borderless) {
				return;
			}
			if (mode == "windowed" && !win.fullscreen && !win.borderless && win.width == targetW && win.height == targetH) {
				return;
			}
		}

		clearPendingVerify();
		applyingMode = true;

		var desk = getDesktopBounds(win, targetDisp);

		if (mode == "default") {
			if (targetIdx >= 0) {
				if (initialFullscreen) {
					enterDesktopFullscreen(win, desk, monitorDiffers);
				} else {
					var wasFsOrBorderless = win.fullscreen || win.borderless || stage.displayState != StageDisplayState.NORMAL;
					if (stage.displayState != StageDisplayState.NORMAL) {
						stage.displayState = StageDisplayState.NORMAL;
					}
					if (win.fullscreen) {
						win.fullscreen = false;
					}
					if (win.maximized) {
						win.maximized = false;
					}
					if (win.borderless != initialBorderless) {
						win.borderless = initialBorderless;
					}
					var clamped = clampWindowedSize(initialW, initialH, desk.width, desk.height);
					var winW = clamped.width;
					var winH = clamped.height;
					var posX = desk.x + Math.round((desk.width - winW) * 0.5);
					var posY = desk.y + Math.round((desk.height - winH) * 0.5);
					if (!initialBorderless && posY < desk.y + 32) {
						posY = desk.y + 32;
					}
					if (win.width != winW || win.height != winH) {
						win.resize(winW, winH);
					}
					if (win.x != posX || win.y != posY) {
						win.move(posX, posY);
					}
					if (wasFsOrBorderless || monitorDiffers || win.width != winW || win.height != winH) {
						armPendingVerify(initialBorderless, posX, posY, winW, winH);
					}
				}
			} else if (initialFullscreen) {
				enterDesktopFullscreen(win, desk, false);
			} else {
				var wasFsOrBorderless = win.fullscreen || win.borderless || stage.displayState != StageDisplayState.NORMAL;
				if (stage.displayState != StageDisplayState.NORMAL) {
					stage.displayState = StageDisplayState.NORMAL;
				}
				if (win.fullscreen) {
					win.fullscreen = false;
				}
				if (win.maximized) {
					win.maximized = false;
				}
				if (win.borderless != initialBorderless) {
					win.borderless = initialBorderless;
				}
				if (win.width != initialW || win.height != initialH) {
					win.resize(initialW, initialH);
				}
				if (win.x != initialX || win.y != initialY) {
					win.move(initialX, initialY);
				}
				if (wasFsOrBorderless || win.width != initialW || win.height != initialH || win.x != initialX || win.y != initialY) {
					armPendingVerify(initialBorderless, initialX, initialY, initialW, initialH);
				}
			}
		} else if (mode == "fullscreen" || (mode == "borderless" && useFullscreenForBorderless)) {
			enterDesktopFullscreen(win, desk, monitorDiffers);
		} else if (mode == "borderless") {
			if (stage.displayState != StageDisplayState.NORMAL) {
				stage.displayState = StageDisplayState.NORMAL;
			}
			if (win.fullscreen) {
				win.fullscreen = false;
			}
			if (win.maximized) {
				win.maximized = false;
			}
			if (!win.borderless) {
				win.borderless = true;
			}
			if (win.width != desk.width || win.height != desk.height) {
				win.resize(desk.width, desk.height);
			}
			if (win.x != desk.x || win.y != desk.y) {
				win.move(desk.x, desk.y);
			}
			armPendingVerify(true, desk.x, desk.y, desk.width, desk.height);
		} else {
			// Windowed mode: cleanly leave fullscreen & borderless before sizing/positioning.
			var wasFullscreenOrBorderless = win.fullscreen || win.borderless || stage.displayState != StageDisplayState.NORMAL;
			if (stage.displayState != StageDisplayState.NORMAL) {
				stage.displayState = StageDisplayState.NORMAL;
			}
			if (win.fullscreen) {
				win.fullscreen = false;
			}
			if (win.borderless) {
				win.borderless = false;
			}
			// Only unmaximize if currently maximized; calling SDL_RestoreWindow unconditionally overrides geometry on Windows.
			if (win.maximized) {
				win.maximized = false;
			}

			var clamped = clampWindowedSize(targetW, targetH, desk.width, desk.height);
			var winW = clamped.width;
			var winH = clamped.height;

			var posX = desk.x + Math.round((desk.width - winW) * 0.5);
			var posY = desk.y + Math.round((desk.height - winH) * 0.5);
			// SDL positions client area (top excluding OS titlebar); ensure at least 32px clearance so titlebar stays draggable.
			if (posY < desk.y + 32) {
				posY = desk.y + 32;
			}

			if (win.width != winW || win.height != winH) {
				win.resize(winW, winH);
			}
			win.move(posX, posY);

			if (wasFullscreenOrBorderless || win.width != winW || win.height != winH) {
				armPendingVerify(false, posX, posY, winW, winH);
			}
		}

		appliedMode = mode;
		appliedMonitor = targetMonitor;
		appliedW = targetW;
		appliedH = targetH;
		applyingMode = false;
	}

	function resolveTargetDisplay(win:Window, monitorIdx:Int):Display {
		if (monitorIdx >= 0) {
			var d = System.getDisplay(monitorIdx);
			if (d != null) {
				return d;
			}
		}
		return win.display;
	}

	function getDesktopBounds(win:Window, disp:Display):{x:Int, y:Int, width:Int, height:Int} {
		var d = disp != null ? disp : win.display;
		if (d != null) {
			if (d.bounds != null && d.bounds.width > 0 && d.bounds.height > 0) {
				return {
					x: Std.int(d.bounds.x),
					y: Std.int(d.bounds.y),
					width: Std.int(d.bounds.width),
					height: Std.int(d.bounds.height)
				};
			}
			if (d.currentMode != null && d.currentMode.width > 0 && d.currentMode.height > 0) {
				return {
					x: 0,
					y: 0,
					width: d.currentMode.width,
					height: d.currentMode.height
				};
			}
		}
		return {x: 0, y: 0, width: 1920, height: 1080};
	}

	function clampWindowedSize(targetW:Int, targetH:Int, deskW:Int, deskH:Int):{width:Int, height:Int} {
		var w = targetW > 64 ? targetW : 64;
		var h = targetH > 64 ? targetH : 64;
		// Reserve minimal vertical headroom if window matches desktop height so titlebar stays visible
		var usableH = deskH > 200 ? deskH - 40 : deskH;
		if (w <= deskW && h <= usableH) {
			return {width: w, height: h};
		}
		var scale = Math.min(deskW / w, usableH / h);
		var clampedW = Math.round(w * scale);
		var clampedH = Math.round(h * scale);
		if (clampedW < 320) clampedW = 320;
		if (clampedH < 240) clampedH = 240;
		return {width: clampedW, height: clampedH};
	}

	function armPendingVerify(borderless:Bool, x:Int, y:Int, w:Int, h:Int):Void {
		expectBorderless = borderless;
		expectX = x;
		expectY = y;
		expectW = w;
		expectH = h;
		if (!verifyPending && stage != null) {
			verifyPending = true;
			stage.addEventListener(Event.ENTER_FRAME, onVerifyWindowGeometry, false, 15000);
		}
	}

	function clearPendingVerify():Void {
		if (verifyPending && stage != null) {
			verifyPending = false;
			stage.removeEventListener(Event.ENTER_FRAME, onVerifyWindowGeometry);
		}
	}

	function onVerifyWindowGeometry(_:Event):Void {
		clearPendingVerify();
		if (stage == null || stage.window == null) {
			return;
		}
		var win = stage.window;
		var mode = settings.getDisplayMode();
		if (mode == "fullscreen"
			|| (mode == "default" && initialFullscreen)
			|| (mode == "borderless" && useFullscreenForBorderless)) {
			return;
		}
		applyingMode = true;
		if (win.maximized) {
			win.maximized = false;
		}
		if (win.borderless != expectBorderless) {
			win.borderless = expectBorderless;
		}
		if (win.width != expectW || win.height != expectH) {
			win.resize(expectW, expectH);
		}
		if (win.x != expectX || win.y != expectY) {
			win.move(expectX, expectY);
		}
		applyingMode = false;
	}

	public function destroy():Void {
		clearPendingVerify();
		if (stage != null) {
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, true);
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false);
			stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyUp, true);
			stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyUp, false);
			stage.removeEventListener(Event.DEACTIVATE, onStageDeactivate);
			stage.removeEventListener(FullScreenEvent.FULL_SCREEN, onExternalFullScreen);
		}
		facade = null;
		stage = null;
		settings = null;
	}
}
