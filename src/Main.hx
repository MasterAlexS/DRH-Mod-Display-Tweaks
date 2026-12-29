package mods.display_tweaks;

import facade.DBFacade;
import mods.api.Context;
import mods.api.Mod;
import openfl.Lib;
import openfl.display.Stage;
import openfl.events.Event;

class Main extends Mod {
	static inline final REFRESH_DEBOUNCE_MS:Int = 450;

	var context:Context;
	var settingsManager:SettingsManager;
	var windowManager:WindowManager;
	var scaleManager:DisplayScaleManager;

	var pendingWindow:Bool = false;
	var flushScheduled:Bool = false;
	var refreshDebounceActive:Bool = false;
	var refreshApplyDeadlineMs:Int = 0;
	var deferredReadyFrames:Int = 0;

	public function new() {
		super();
	}

	override public function init(context:Context):Void {
		this.context = context;
		settingsManager = new SettingsManager(context, scheduleApply);
	}

	override public function ready(context:Context):Void {
		var facade:DBFacade = context.core.facade;
		if (facade == null || facade.stageRef == null) {
			return;
		}

		settingsManager.onReady(facade);
		windowManager = new WindowManager(facade, settingsManager, logWarning);
		scaleManager = new DisplayScaleManager(facade, settingsManager, logWarning);

		applyNow(!settingsManager.isMobile && (
			settingsManager.getDisplayMode() != "default"
			|| settingsManager.getMonitorIndex() >= 0
			|| settingsManager.getRefreshRate() != "auto"
		));

		// Run one extra alignment pass after Starling finishes root/context initialization on boot.
		deferredReadyFrames = 2;
		facade.stageRef.addEventListener(Event.ENTER_FRAME, onBootDeferredSync, false, -50);
	}

	function onBootDeferredSync(_:Event):Void {
		deferredReadyFrames--;
		if (deferredReadyFrames > 0) {
			return;
		}
		if (context != null && context.core != null && context.core.facade != null && context.core.facade.stageRef != null) {
			context.core.facade.stageRef.removeEventListener(Event.ENTER_FRAME, onBootDeferredSync);
		}
		if (scaleManager != null) {
			scaleManager.apply();
		}
	}

	function scheduleApply(reconfigureWindow:Bool, debounceRefresh:Bool = false):Void {
		var stage:Stage = context != null && context.core != null && context.core.facade != null ? context.core.facade.stageRef : null;
		if (reconfigureWindow && debounceRefresh) {
			if (stage != null) {
				refreshApplyDeadlineMs = Lib.getTimer() + REFRESH_DEBOUNCE_MS;
				if (!refreshDebounceActive) {
					refreshDebounceActive = true;
					stage.addEventListener(Event.ENTER_FRAME, onRefreshDebounceFrame, false, -50);
				}
				return;
			}
		} else if (reconfigureWindow) {
			cancelRefreshDebounce();
		}
		if (reconfigureWindow) {
			pendingWindow = true;
		}
		if (stage == null) {
			applyNow(pendingWindow);
			pendingWindow = false;
			return;
		}
		if (!flushScheduled) {
			flushScheduled = true;
			stage.addEventListener(Event.EXIT_FRAME, onFlushApply, false, -50);
		}
	}

	function onRefreshDebounceFrame(_:Event):Void {
		if (Lib.getTimer() < refreshApplyDeadlineMs) {
			return;
		}
		cancelRefreshDebounce();
		scheduleApply(true, false);
	}

	function cancelRefreshDebounce():Void {
		if (!refreshDebounceActive) {
			return;
		}
		refreshDebounceActive = false;
		var stage:Stage = context != null && context.core != null && context.core.facade != null ? context.core.facade.stageRef : null;
		if (stage != null) {
			stage.removeEventListener(Event.ENTER_FRAME, onRefreshDebounceFrame);
		}
	}

	function onFlushApply(_:Event):Void {
		var stage:Stage = context != null && context.core != null && context.core.facade != null ? context.core.facade.stageRef : null;
		if (stage != null) {
			stage.removeEventListener(Event.EXIT_FRAME, onFlushApply);
		}
		flushScheduled = false;
		var doWindow = pendingWindow;
		pendingWindow = false;
		applyNow(doWindow);
	}

	function applyNow(reconfigureWindow:Bool):Void {
		if (windowManager == null || scaleManager == null || settingsManager == null) {
			return;
		}
		if (reconfigureWindow) {
			scaleManager.setResizeSuppressed(true);
			windowManager.applyWindowMode(
				settingsManager.getDisplayMode(),
				settingsManager.getResolutionWidth(),
				settingsManager.getResolutionHeight()
			);
			scaleManager.setResizeSuppressed(false);
		}
		scaleManager.apply();
	}

	function logWarning(msg:String):Void {
		if (context != null) {
			context.log(msg);
		}
	}

	override public function dispose():Void {
		cancelRefreshDebounce();
		var stage:Stage = context != null && context.core != null && context.core.facade != null ? context.core.facade.stageRef : null;
		if (stage != null) {
			stage.removeEventListener(Event.ENTER_FRAME, onBootDeferredSync);
			stage.removeEventListener(Event.EXIT_FRAME, onFlushApply);
		}
		if (scaleManager != null) {
			scaleManager.destroy();
			scaleManager = null;
		}
		if (windowManager != null) {
			windowManager.destroy();
			windowManager = null;
		}
		if (settingsManager != null) {
			settingsManager.dispose();
			settingsManager = null;
		}
		context = null;
	}
}
