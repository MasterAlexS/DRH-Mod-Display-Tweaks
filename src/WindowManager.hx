package mods.display_tweaks;

import facade.DBFacade;
import lime.system.Display;
import lime.system.DisplayMode;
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
	var logFn:Null<String->Void>;
	var listenersAttached:Bool = false;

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
	var appliedRefreshRate:String = "auto";
	var exclusiveModeActive:Bool = false;
	var appliedModeW:Int = 0;
	var appliedModeH:Int = 0;
	var appliedModeHz:Int = 0;
	var appliedW:Int = 0;
	var appliedH:Int = 0;

	var verifyPending:Bool = false;
	var expectBorderless:Bool = false;
	var expectX:Int = 0;
	var expectY:Int = 0;
	var expectW:Int = 0;
	var expectH:Int = 0;

	public function new(facade:DBFacade, settings:SettingsManager, ?logFn:String->Void) {
		this.facade = facade;
		this.stage = facade.stageRef;
		this.settings = settings;
		this.logFn = logFn;
		useFullscreenForBorderless = Sys.systemName() == "Linux";

		if (settings != null && settings.isMobile) {
			return;
		}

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
		listenersAttached = true;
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

	function isDesktopRefreshMatch(disp:Null<Display>, targetHz:Int):Bool {
		if (targetHz <= 0 || settings == null) {
			return false;
		}
		var info = settings.getDesktopInfo(disp);
		return info != null && info.refreshRate > 0 && info.refreshRate == targetHz;
	}

	function findBestDisplayMode(disp:Null<Display>, targetHz:Int, targetW:Int, targetH:Int):Null<DisplayMode> {
		if (disp == null || disp.supportedModes == null || targetHz <= 0) {
			return null;
		}
		var natW = 0;
		var natH = 0;
		var prefFmt:Dynamic = null;
		var deskInfo = settings != null ? settings.getDesktopInfo(disp) : null;
		if (deskInfo != null && deskInfo.width > 0 && deskInfo.height > 0) {
			natW = deskInfo.width;
			natH = deskInfo.height;
			prefFmt = deskInfo.pixelFormat;
		} else if (disp.currentMode != null && disp.currentMode.width > 0 && disp.currentMode.height > 0) {
			natW = disp.currentMode.width;
			natH = disp.currentMode.height;
			prefFmt = disp.currentMode.pixelFormat;
		} else if (disp.bounds != null && disp.bounds.width > 0 && disp.bounds.height > 0) {
			natW = Std.int(disp.bounds.width);
			natH = Std.int(disp.bounds.height);
		}

		var bestNative:Null<DisplayMode> = null;
		var bestRequested:Null<DisplayMode> = null;
		var bestLargest:Null<DisplayMode> = null;
		var bestLargestArea:Int = -1;

		for (m in disp.supportedModes) {
			if (m == null || m.refreshRate != targetHz || m.width <= 0 || m.height <= 0) {
				continue;
			}
			var sameFmt = (prefFmt != null && m.pixelFormat == prefFmt);
			if (natW > 0 && natH > 0 && m.width == natW && m.height == natH) {
				if (bestNative == null || (sameFmt && bestNative.pixelFormat != prefFmt)) {
					bestNative = m;
				}
			}
			if (targetW > 0 && targetH > 0 && m.width == targetW && m.height == targetH) {
				if (bestRequested == null || (sameFmt && bestRequested.pixelFormat != prefFmt)) {
					bestRequested = m;
				}
			}
			var area = m.width * m.height;
			if (area > bestLargestArea || (area == bestLargestArea && sameFmt && (bestLargest == null || bestLargest.pixelFormat != prefFmt))) {
				bestLargestArea = area;
				bestLargest = m;
			}
		}
		if (bestNative != null) {
			return bestNative;
		}
		if (bestRequested != null) {
			return bestRequested;
		}
		return bestLargest;
	}

	function clearExclusiveDisplayMode(win:Window):Void {
		if (win == null || !exclusiveModeActive) {
			if (settings != null) {
				settings.exclusiveModeLocked = false;
			}
			return;
		}
		try {
			win.displayMode = null;
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("displayMode reset skipped: " + Std.string(e));
			}
		}
		try {
			win.minimizeOnFocusLoss = true;
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("minimizeOnFocusLoss restore skipped: " + Std.string(e));
			}
		}
		exclusiveModeActive = false;
		if (settings != null) {
			settings.exclusiveModeLocked = false;
		}
		appliedModeW = 0;
		appliedModeH = 0;
		appliedModeHz = 0;
	}

	function notifyGameFrameRates(hz:Int):Void {
		if (facade == null || facade.displayTimingSettings == null || facade.displayTimingSettings.frameRates == null || hz <= 0) {
			return;
		}
		try {
			if (facade.displayTimingSettings.frameRates.rememberMonitor(hz * 1.0)) {
				@:privateAccess facade.displayTimingSettings.notify("fps");
			}
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("frameRates notify skipped: " + Std.string(e));
			}
		}
	}

	function enterFullscreenWithRefresh(win:Window, targetDisp:Null<Display>, desk:{x:Int, y:Int, width:Int, height:Int},
			moveToMonitor:Bool, targetRefresh:String, targetW:Int, targetH:Int):Void {
		var targetHz:Null<Int> = (targetRefresh != null && targetRefresh != "auto") ? Std.parseInt(targetRefresh) : null;
		if (targetHz != null && targetHz > 0) {
			if (isDesktopRefreshMatch(targetDisp, targetHz)) {
				clearExclusiveDisplayMode(win);
				enterDesktopFullscreen(win, desk, moveToMonitor);
				notifyGameFrameRates(targetHz);
				return;
			}
			var matched = findBestDisplayMode(targetDisp, targetHz, targetW, targetH);
			if (matched != null) {
				if (moveToMonitor) {
					clearExclusiveDisplayMode(win);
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
				var modeDiffers = !exclusiveModeActive || moveToMonitor
					|| appliedModeW != matched.width || appliedModeH != matched.height || appliedModeHz != matched.refreshRate
					|| !win.fullscreen;
				if (modeDiffers) {
					if (win.borderless) {
						win.borderless = false;
					}
					if (win.maximized) {
						win.maximized = false;
					}
					try {
						win.minimizeOnFocusLoss = false;
					} catch (_:Dynamic) {}
					if (settings != null) {
						settings.getDesktopInfo(targetDisp);
						settings.exclusiveModeLocked = true;
					}
					var modeSetOk = false;
					try {
						win.displayMode = matched;
						modeSetOk = true;
					} catch (e:Dynamic) {
						if (logFn != null) {
							logFn("displayMode switch skipped (" + targetHz + " Hz): " + Std.string(e));
						}
					}
					if (!modeSetOk) {
						clearExclusiveDisplayMode(win);
						enterDesktopFullscreen(win, desk, false);
						return;
					}
					if (stage.displayState != StageDisplayState.FULL_SCREEN_INTERACTIVE) {
						stage.displayState = StageDisplayState.FULL_SCREEN_INTERACTIVE;
					}
					if (!win.fullscreen) {
						win.fullscreen = true;
					}
					exclusiveModeActive = true;
					appliedModeW = matched.width;
					appliedModeH = matched.height;
					appliedModeHz = matched.refreshRate;
					notifyGameFrameRates(matched.refreshRate);
				}
				return;
			}
			if (logFn != null && appliedRefreshRate != targetRefresh) {
				logFn("No DisplayMode matched " + targetHz + " Hz; using desktop fullscreen.");
			}
		}
		clearExclusiveDisplayMode(win);
		enterDesktopFullscreen(win, desk, moveToMonitor);
	}

	public function applyWindowMode(mode:String, targetW:Int, targetH:Int, force:Bool = false):Void {
		if (settings == null || settings.isMobile || stage == null) {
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

		var targetRefresh = settings.getRefreshRate();
		if (targetRefresh == null || targetRefresh.length == 0) {
			targetRefresh = "auto";
		}
		var targetHz:Null<Int> = (mode == "fullscreen" && targetRefresh != "auto") ? Std.parseInt(targetRefresh) : null;
		var matchesDesktopHz = (mode == "fullscreen" && targetHz != null && targetHz > 0 && isDesktopRefreshMatch(targetDisp, targetHz));
		var matchedMode:Null<DisplayMode> = (mode == "fullscreen" && !matchesDesktopHz && targetHz != null && targetHz > 0)
			? findBestDisplayMode(targetDisp, targetHz, targetW, targetH)
			: null;
		var refreshChanged = false;
		if (mode == "fullscreen") {
			if (appliedRefreshRate != targetRefresh) {
				refreshChanged = true;
			} else if (matchesDesktopHz) {
				refreshChanged = exclusiveModeActive;
			} else if (matchedMode != null) {
				refreshChanged = !exclusiveModeActive
					|| appliedModeW != matchedMode.width
					|| appliedModeH != matchedMode.height
					|| appliedModeHz != matchedMode.refreshRate;
			} else if (exclusiveModeActive) {
				refreshChanged = true;
			}
		} else {
			refreshChanged = exclusiveModeActive || appliedRefreshRate != "auto";
		}

		var useDesktopFs = mode == "fullscreen" || (mode == "borderless" && useFullscreenForBorderless) || (mode == "default" && initialFullscreen);

		if (!force && !monitorChanged && !refreshChanged && appliedMode == mode && appliedW == targetW && appliedH == targetH) {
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
		var dpiScale = getDpiScale(win);
		var titleClearance = Math.round(32 * dpiScale);

		if (mode == "default") {
			clearExclusiveDisplayMode(win);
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
					var clamped = clampWindowedSize(initialW, initialH, desk.width, desk.height, dpiScale);
					var winW = clamped.width;
					var winH = clamped.height;
					var posX = desk.x + Math.round((desk.width - winW) * 0.5);
					var posY = desk.y + Math.round((desk.height - winH) * 0.5);
					if (!initialBorderless && posY < desk.y + titleClearance) {
						posY = desk.y + titleClearance;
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
		} else if (mode == "fullscreen") {
			enterFullscreenWithRefresh(win, targetDisp, desk, monitorDiffers, targetRefresh, targetW, targetH);
		} else if (mode == "borderless" && useFullscreenForBorderless) {
			clearExclusiveDisplayMode(win);
			enterDesktopFullscreen(win, desk, monitorDiffers);
		} else if (mode == "borderless") {
			clearExclusiveDisplayMode(win);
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
			clearExclusiveDisplayMode(win);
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

			var clamped = clampWindowedSize(targetW, targetH, desk.width, desk.height, dpiScale);
			var winW = clamped.width;
			var winH = clamped.height;

			var posX = desk.x + Math.round((desk.width - winW) * 0.5);
			var posY = desk.y + Math.round((desk.height - winH) * 0.5);
			// SDL positions client area (top excluding OS titlebar); scale clearance by DPI so titlebar stays draggable.
			if (posY < desk.y + titleClearance) {
				posY = desk.y + titleClearance;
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
		appliedRefreshRate = mode == "fullscreen" ? targetRefresh : "auto";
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

	static inline function getDpiScale(win:Null<Window>):Float {
		var s = (win != null && win.scale > 0) ? win.scale : 1.0;
		return Math.max(1.0, Math.min(3.0, s));
	}

	function clampWindowedSize(targetW:Int, targetH:Int, deskW:Int, deskH:Int, dpiScale:Float = 1.0):{width:Int, height:Int} {
		var w = targetW > 64 ? targetW : 64;
		var h = targetH > 64 ? targetH : 64;
		// Scale vertical headroom by DPI so titlebar stays visible at 125%-200% OS scaling.
		var headroom = Math.round(40 * dpiScale);
		var usableH = deskH > (headroom + 160) ? (deskH - headroom) : deskH;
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
		if (stage != null && stage.window != null) {
			clearExclusiveDisplayMode(stage.window);
		}
		if (stage != null && listenersAttached) {
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, true);
			stage.removeEventListener(KeyboardEvent.KEY_DOWN, onKeyDown, false);
			stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyUp, true);
			stage.removeEventListener(KeyboardEvent.KEY_UP, onKeyUp, false);
			stage.removeEventListener(Event.DEACTIVATE, onStageDeactivate);
			stage.removeEventListener(FullScreenEvent.FULL_SCREEN, onExternalFullScreen);
			listenersAttached = false;
		}
		logFn = null;
		facade = null;
		stage = null;
		settings = null;
	}
}
