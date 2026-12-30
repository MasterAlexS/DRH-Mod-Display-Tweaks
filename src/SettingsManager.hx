package mods.display_tweaks;

import facade.DBFacade;
import lime.system.Display;
import lime.system.System;
import mods.api.Context;
import mods.api.settings.Choice;
import mods.api.settings.Flag;
import mods.api.settings.Slider;
import openfl.Lib;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.events.Event;
import openfl.geom.Rectangle;
import openfl.text.TextField;
import settings.model.SettingChoice;
import settings.model.SettingDefinition;

typedef ResolutionEntry = {
	var value:String;
	var label:String;
	var width:Int;
	var height:Int;
	var aspectId:String;
}

typedef MonitorProfile = {
	var display_mode:String;
	var refresh_rate:String;
	var aspect_ratio:String;
	var resolution:String;
	var view_option:String;
	var keep_side_art:Bool;
	var dungeon_fov:Float;
	var hud_scale:Float;
	var hud_ultrawide:String;
	var render_scale:Float;
	var upscaler_mode:String;
	var filter_preset:String;
	var filter_sharpness:Float;
}

typedef DesktopDisplayInfo = {
	var width:Int;
	var height:Int;
	var refreshRate:Int;
	var pixelFormat:Dynamic;
}

class SettingsManager {
	static inline final GAME_MODE_SETTING_ID = "mods.display_tweaks.display_mode";
	static inline final GAME_MONITOR_ID = "mods.display_tweaks.monitor";
	static inline final PROFILE_SAVE_DEBOUNCE_MS:Int = 300;
	static inline final GAME_REFRESH_RATE_ID = "mods.display_tweaks.refresh_rate";
	static inline final GAME_ASPECT_RATIO_ID = "mods.display_tweaks.aspect_ratio";
	static inline final GAME_RES_SETTING_ID = "mods.display_tweaks.resolution";
	static inline final GAME_VIEW_OPTION_ID = "mods.display_tweaks.view_option";
	static inline final GAME_SIDE_ART_ID = "mods.display_tweaks.keep_side_art";
	static inline final GAME_DUNGEON_FOV_ID = "mods.display_tweaks.dungeon_fov";
	static inline final GAME_HUD_ULTRAWIDE_ID = "mods.display_tweaks.hud_ultrawide";
	static inline final GAME_RENDER_SCALE_ID = "mods.display_tweaks.render_scale";
	static inline final GAME_UPSCALER_ID = "mods.display_tweaks.upscaler_mode";
	static inline final GAME_FILTER_PRESET_ID = "mods.display_tweaks.filter_preset";
	static inline final GAME_SHARPNESS_ID = "mods.display_tweaks.filter_sharpness";
	static inline final HIDDEN_SETTING_CATEGORY = "_mods_hidden";
	static inline final MIN_MONITOR_SLOTS = 8;
	static inline final MONITOR_PROFILES_NAME = "monitor_profiles";

	static final ASPECT_RATIOS:Array<{value:String, label:String, ratio:Float}> = [
		{value: "16:9", label: "16:9", ratio: 16.0 / 9.0},
		{value: "16:10", label: "16:10", ratio: 16.0 / 10.0},
		{value: "21:9", label: "21:9", ratio: 21.0 / 9.0},
		{value: "4:3", label: "4:3", ratio: 4.0 / 3.0},
		{value: "32:9", label: "32:9", ratio: 32.0 / 9.0},
		{value: "5:4", label: "5:4", ratio: 5.0 / 4.0},
		{value: "3:2", label: "3:2", ratio: 3.0 / 2.0},
		{value: "1:1", label: "1:1", ratio: 1.0}
	];

	static final ALL_RESOLUTIONS:Array<ResolutionEntry> = [
		// 16:9
		{value: "640x360", label: "640x360", width: 640, height: 360, aspectId: "16:9"},
		{value: "854x480", label: "854x480", width: 854, height: 480, aspectId: "16:9"},
		{value: "960x540", label: "960x540", width: 960, height: 540, aspectId: "16:9"},
		{value: "1024x576", label: "1024x576", width: 1024, height: 576, aspectId: "16:9"},
		{value: "1152x648", label: "1152x648", width: 1152, height: 648, aspectId: "16:9"},
		{value: "1280x720", label: "1280x720", width: 1280, height: 720, aspectId: "16:9"},
		{value: "1360x768", label: "1360x768", width: 1360, height: 768, aspectId: "16:9"},
		{value: "1366x768", label: "1366x768", width: 1366, height: 768, aspectId: "16:9"},
		{value: "1536x864", label: "1536x864", width: 1536, height: 864, aspectId: "16:9"},
		{value: "1600x900", label: "1600x900", width: 1600, height: 900, aspectId: "16:9"},
		{value: "1920x1080", label: "1920x1080", width: 1920, height: 1080, aspectId: "16:9"},
		{value: "2048x1152", label: "2048x1152", width: 2048, height: 1152, aspectId: "16:9"},
		{value: "2560x1440", label: "2560x1440", width: 2560, height: 1440, aspectId: "16:9"},
		{value: "2880x1620", label: "2880x1620", width: 2880, height: 1620, aspectId: "16:9"},
		{value: "3200x1800", label: "3200x1800", width: 3200, height: 1800, aspectId: "16:9"},
		{value: "3840x2160", label: "3840x2160", width: 3840, height: 2160, aspectId: "16:9"},
		{value: "4096x2304", label: "4096x2304", width: 4096, height: 2304, aspectId: "16:9"},
		{value: "5120x2880", label: "5120x2880", width: 5120, height: 2880, aspectId: "16:9"},
		{value: "7680x4320", label: "7680x4320", width: 7680, height: 4320, aspectId: "16:9"},
		// 16:10
		{value: "640x400", label: "640x400", width: 640, height: 400, aspectId: "16:10"},
		{value: "720x450", label: "720x450", width: 720, height: 450, aspectId: "16:10"},
		{value: "960x600", label: "960x600", width: 960, height: 600, aspectId: "16:10"},
		{value: "1024x640", label: "1024x640", width: 1024, height: 640, aspectId: "16:10"},
		{value: "1152x720", label: "1152x720", width: 1152, height: 720, aspectId: "16:10"},
		{value: "1280x800", label: "1280x800", width: 1280, height: 800, aspectId: "16:10"},
		{value: "1440x900", label: "1440x900", width: 1440, height: 900, aspectId: "16:10"},
		{value: "1680x1050", label: "1680x1050", width: 1680, height: 1050, aspectId: "16:10"},
		{value: "1920x1200", label: "1920x1200", width: 1920, height: 1200, aspectId: "16:10"},
		{value: "2304x1440", label: "2304x1440", width: 2304, height: 1440, aspectId: "16:10"},
		{value: "2560x1600", label: "2560x1600", width: 2560, height: 1600, aspectId: "16:10"},
		{value: "2880x1800", label: "2880x1800", width: 2880, height: 1800, aspectId: "16:10"},
		{value: "3072x1920", label: "3072x1920", width: 3072, height: 1920, aspectId: "16:10"},
		{value: "3200x2000", label: "3200x2000", width: 3200, height: 2000, aspectId: "16:10"},
		{value: "3840x2400", label: "3840x2400", width: 3840, height: 2400, aspectId: "16:10"},
		// 21:9
		{value: "1280x540", label: "1280x540", width: 1280, height: 540, aspectId: "21:9"},
		{value: "1680x720", label: "1680x720", width: 1680, height: 720, aspectId: "21:9"},
		{value: "1920x810", label: "1920x810", width: 1920, height: 810, aspectId: "21:9"},
		{value: "2100x900", label: "2100x900", width: 2100, height: 900, aspectId: "21:9"},
		{value: "2560x1080", label: "2560x1080", width: 2560, height: 1080, aspectId: "21:9"},
		{value: "2880x1200", label: "2880x1200", width: 2880, height: 1200, aspectId: "21:9"},
		{value: "3440x1440", label: "3440x1440", width: 3440, height: 1440, aspectId: "21:9"},
		{value: "3840x1600", label: "3840x1600", width: 3840, height: 1600, aspectId: "21:9"},
		{value: "5120x2160", label: "5120x2160", width: 5120, height: 2160, aspectId: "21:9"},
		// 4:3
		{value: "640x480", label: "640x480", width: 640, height: 480, aspectId: "4:3"},
		{value: "800x600", label: "800x600", width: 800, height: 600, aspectId: "4:3"},
		{value: "960x720", label: "960x720", width: 960, height: 720, aspectId: "4:3"},
		{value: "1024x768", label: "1024x768", width: 1024, height: 768, aspectId: "4:3"},
		{value: "1152x864", label: "1152x864", width: 1152, height: 864, aspectId: "4:3"},
		{value: "1280x960", label: "1280x960", width: 1280, height: 960, aspectId: "4:3"},
		{value: "1400x1050", label: "1400x1050", width: 1400, height: 1050, aspectId: "4:3"},
		{value: "1440x1080", label: "1440x1080", width: 1440, height: 1080, aspectId: "4:3"},
		{value: "1600x1200", label: "1600x1200", width: 1600, height: 1200, aspectId: "4:3"},
		{value: "1920x1440", label: "1920x1440", width: 1920, height: 1440, aspectId: "4:3"},
		{value: "2048x1536", label: "2048x1536", width: 2048, height: 1536, aspectId: "4:3"},
		{value: "2560x1920", label: "2560x1920", width: 2560, height: 1920, aspectId: "4:3"},
		{value: "2880x2160", label: "2880x2160", width: 2880, height: 2160, aspectId: "4:3"},
		{value: "3200x2400", label: "3200x2400", width: 3200, height: 2400, aspectId: "4:3"},
		// 32:9
		{value: "1280x360", label: "1280x360", width: 1280, height: 360, aspectId: "32:9"},
		{value: "1920x540", label: "1920x540", width: 1920, height: 540, aspectId: "32:9"},
		{value: "2560x720", label: "2560x720", width: 2560, height: 720, aspectId: "32:9"},
		{value: "3200x900", label: "3200x900", width: 3200, height: 900, aspectId: "32:9"},
		{value: "3840x1080", label: "3840x1080", width: 3840, height: 1080, aspectId: "32:9"},
		{value: "5120x1440", label: "5120x1440", width: 5120, height: 1440, aspectId: "32:9"},
		{value: "7680x2160", label: "7680x2160", width: 7680, height: 2160, aspectId: "32:9"},
		// 5:4
		{value: "640x512", label: "640x512", width: 640, height: 512, aspectId: "5:4"},
		{value: "960x768", label: "960x768", width: 960, height: 768, aspectId: "5:4"},
		{value: "1280x1024", label: "1280x1024", width: 1280, height: 1024, aspectId: "5:4"},
		{value: "1600x1280", label: "1600x1280", width: 1600, height: 1280, aspectId: "5:4"},
		{value: "1800x1440", label: "1800x1440", width: 1800, height: 1440, aspectId: "5:4"},
		{value: "2560x2048", label: "2560x2048", width: 2560, height: 2048, aspectId: "5:4"},
		// 3:2
		{value: "720x480", label: "720x480", width: 720, height: 480, aspectId: "3:2"},
		{value: "1080x720", label: "1080x720", width: 1080, height: 720, aspectId: "3:2"},
		{value: "1440x960", label: "1440x960", width: 1440, height: 960, aspectId: "3:2"},
		{value: "1920x1280", label: "1920x1280", width: 1920, height: 1280, aspectId: "3:2"},
		{value: "2160x1440", label: "2160x1440", width: 2160, height: 1440, aspectId: "3:2"},
		{value: "2256x1504", label: "2256x1504", width: 2256, height: 1504, aspectId: "3:2"},
		{value: "2400x1600", label: "2400x1600", width: 2400, height: 1600, aspectId: "3:2"},
		{value: "2880x1920", label: "2880x1920", width: 2880, height: 1920, aspectId: "3:2"},
		{value: "3000x2000", label: "3000x2000", width: 3000, height: 2000, aspectId: "3:2"},
		// 1:1
		{value: "480x480", label: "480x480", width: 480, height: 480, aspectId: "1:1"},
		{value: "600x600", label: "600x600", width: 600, height: 600, aspectId: "1:1"},
		{value: "720x720", label: "720x720", width: 720, height: 720, aspectId: "1:1"},
		{value: "800x800", label: "800x800", width: 800, height: 800, aspectId: "1:1"},
		{value: "900x900", label: "900x900", width: 900, height: 900, aspectId: "1:1"},
		{value: "1024x1024", label: "1024x1024", width: 1024, height: 1024, aspectId: "1:1"},
		{value: "1080x1080", label: "1080x1080", width: 1080, height: 1080, aspectId: "1:1"},
		{value: "1200x1200", label: "1200x1200", width: 1200, height: 1200, aspectId: "1:1"},
		{value: "1440x1440", label: "1440x1440", width: 1440, height: 1440, aspectId: "1:1"},
		{value: "1920x1920", label: "1920x1920", width: 1920, height: 1920, aspectId: "1:1"},
		{value: "2160x2160", label: "2160x2160", width: 2160, height: 2160, aspectId: "1:1"}
	];

	public var isMobile(default, null):Bool = false;
	public var exclusiveModeLocked:Bool = false;

	var context:Context;
	var onScheduleApply:Bool->Bool->Void;
	var desktopInfoByDisplayId:Map<Int, DesktopDisplayInfo> = new Map();

	var displayModeChoice:Choice;
	var monitorChoice:Choice;
	var refreshRateChoice:Choice;
	var aspectRatioChoice:Choice;
	var resolutionChoice:Choice;
	var viewOptionChoice:Choice;
	var keepSideArtFlag:Flag;
	var dungeonFovSlider:Slider;
	var hudScaleSlider:Slider;
	var hudUltrawideChoice:Choice;
	var renderScaleSlider:Slider;
	var upscalerChoice:Choice;
	var filterPresetChoice:Choice;
	var filterSharpnessSlider:Slider;

	var facade:DBFacade;
	var resByValue:Map<String, ResolutionEntry>;
	var resByAspect:Map<String, Array<ResolutionEntry>>;
	var aspectFloatById:Map<String, Float>;
	var lastResByAspect:Map<String, String>;
	var declaredResValues:Map<String, Bool>;
	var declaredMonitorLabels:Map<Int, String> = new Map();
	var declaredRefreshRates:Array<Int>;
	var declaredRefreshValues:Map<String, Bool>;
	var defaultAspectId:String = "16:9";
	var defaultResValue:String = "1920x1080";

	var cachedMonitorId:String = "auto";
	var cachedMonitorIndex:Int = -1;
	var cachedRefreshRate:String = "auto";
	var cachedWidth:Int = 1920;
	var cachedHeight:Int = 1080;
	var cachedAspect:Float = 16.0 / 9.0;
	var cachedKeepSideArt:Bool = true;
	var cachedDungeonFovPct:Float = 100.0;
	var cachedHudScale:Float = 1.0;
	var cachedHudUltrawide:String = "center";
	var cachedHudSpreadRatio:Float = 0.0;
	var cachedRenderScale:Float = 1.0;
	var cachedUpscalerMode:String = "off";
	var cachedFilterPreset:String = "quality";
	var cachedFilterSharpness:Float = 80.0;

	var updatingResolution:Bool = false;
	var readyInitialized:Bool = false;
	var displayListenersAttached:Bool = false;

	var homeCategories:Map<String, String> = new Map();
	var lastChangedSettingId:String = GAME_UPSCALER_ID;
	var pendingListRefresh:Bool = false;
	var pendingMsoFrames:Int = 0;
	var popupLayer:DisplayObjectContainer;
	var hookedPopup:Dynamic;
	var hookedResetBtn:Dynamic;
	var origResetCallback:Dynamic;
	var hookedConfirmPopup:Dynamic;
	var origConfirmLeftCallback:Dynamic;
	var choiceValueBase:Map<TextField, { x:Float, y:Float, w:Float, h:Float }> = new Map();
	var choiceValueFitScheduled:Bool = false;
	var monitorProfiles:Map<String, MonitorProfile> = new Map();
	var activeMonitorId:String = "auto";
	var applyingMonitorProfile:Bool = false;
	var suppressProfileSave:Bool = false;
	var profileSavePending:Bool = false;
	var profileSaveDeadlineMs:Int = 0;

	public function new(context:Context, onScheduleApply:Bool->Bool->Void) {
		this.context = context;
		this.onScheduleApply = onScheduleApply;
		var sysName = Sys.systemName();
		isMobile = (sysName == "Android" || sysName == "iOS");

		resByValue = new Map<String, ResolutionEntry>();
		resByAspect = new Map<String, Array<ResolutionEntry>>();
		aspectFloatById = new Map<String, Float>();
		lastResByAspect = new Map<String, String>();
		declaredResValues = new Map<String, Bool>();
		declaredRefreshRates = [];
		declaredRefreshValues = new Map<String, Bool>();

		for (ar in ASPECT_RATIOS) {
			aspectFloatById.set(ar.value, ar.ratio);
			resByAspect.set(ar.value, []);
		}
		for (entry in ALL_RESOLUTIONS) {
			resByValue.set(entry.value, entry);
			var list = resByAspect.get(entry.aspectId);
			if (list != null) {
				list.push(entry);
			}
		}

		recordConnectedDesktopModes(true);
		registerConnectedDisplayResolutions();
		collectDeclaredRefreshRates();
		var startDisp = getStartupDisplay();
		var startSize = getDisplayNativeSize(startDisp);
		var startEntry = ensureResolutionEntry(startSize.w, startSize.h, true);
		if (startEntry != null) {
			defaultAspectId = startEntry.aspectId;
			defaultResValue = startEntry.value;
		} else {
			defaultAspectId = findClosestAspectId(startSize.w, startSize.h);
			var startList = resByAspect.get(defaultAspectId);
			if (startList != null && startList.length > 0) {
				defaultResValue = pickLargestFitting(startList, startSize.w, startSize.h).value;
			}
		}

		registerSettings();
	}

	function getStartupDisplay():Null<Display> {
		if (Lib.current != null && Lib.current.stage != null && Lib.current.stage.window != null) {
			var d = Lib.current.stage.window.display;
			if (d != null) {
				return d;
			}
		}
		return System.getDisplay(0);
	}

	function cacheDesktopInfo(disp:Null<Display>, forceOverwrite:Bool):Void {
		if (disp == null) {
			return;
		}
		var id = disp.id;
		if (!forceOverwrite && desktopInfoByDisplayId.exists(id)) {
			return;
		}
		var w = 0;
		var h = 0;
		var hz = 0;
		var fmt:Dynamic = null;
		if (disp.currentMode != null && disp.currentMode.width > 0 && disp.currentMode.height > 0) {
			w = disp.currentMode.width;
			h = disp.currentMode.height;
			hz = disp.currentMode.refreshRate > 0 ? disp.currentMode.refreshRate : 0;
			fmt = disp.currentMode.pixelFormat;
		} else if (disp.bounds != null && disp.bounds.width > 0 && disp.bounds.height > 0) {
			w = Std.int(disp.bounds.width);
			h = Std.int(disp.bounds.height);
		}
		if (w > 0 && h > 0) {
			desktopInfoByDisplayId.set(id, {
				width: w,
				height: h,
				refreshRate: hz,
				pixelFormat: fmt
			});
		}
	}

	function recordConnectedDesktopModes(forceOverwrite:Bool):Void {
		if (isMobile) {
			return;
		}
		var count = probeDisplayCount();
		for (i in 0...count) {
			cacheDesktopInfo(System.getDisplay(i), forceOverwrite);
		}
		cacheDesktopInfo(getStartupDisplay(), forceOverwrite);
	}

	public function getDesktopInfo(disp:Null<Display>):Null<DesktopDisplayInfo> {
		if (disp == null) {
			return null;
		}
		if (!exclusiveModeLocked && disp.currentMode != null && disp.currentMode.width > 0 && disp.currentMode.height > 0) {
			cacheDesktopInfo(disp, true);
		} else if (!desktopInfoByDisplayId.exists(disp.id)) {
			cacheDesktopInfo(disp, true);
		}
		return desktopInfoByDisplayId.get(disp.id);
	}

	function getDisplayNativeSize(disp:Null<Display>):{w:Int, h:Int} {
		var info = getDesktopInfo(disp);
		if (info != null && info.width > 0 && info.height > 0) {
			return {w: info.width, h: info.height};
		}
		if (disp != null) {
			if (disp.currentMode != null && disp.currentMode.width > 0 && disp.currentMode.height > 0) {
				return {w: disp.currentMode.width, h: disp.currentMode.height};
			}
			if (disp.bounds != null && disp.bounds.width > 0 && disp.bounds.height > 0) {
				return {w: Std.int(disp.bounds.width), h: Std.int(disp.bounds.height)};
			}
		}
		return {w: 1920, h: 1080};
	}

	function findClosestAspectId(w:Int, h:Int):String {
		var ratio = h > 0 ? (w / h) : (16.0 / 9.0);
		var bestId = "16:9";
		var bestDiff = 1e9;
		for (ar in ASPECT_RATIOS) {
			var diff = Math.abs(ratio - ar.ratio);
			if (diff < bestDiff) {
				bestDiff = diff;
				bestId = ar.value;
			}
		}
		return bestId;
	}

	function ensureResolutionEntry(w:Int, h:Int, allowDynamicInsert:Bool):Null<ResolutionEntry> {
		if (w < 320 || h < 240) {
			return null;
		}
		var val = w + "x" + h;
		var existing = resByValue.get(val);
		if (existing != null) {
			return existing;
		}
		if (!allowDynamicInsert) {
			return null;
		}
		var arId = findClosestAspectId(w, h);
		var entry:ResolutionEntry = {
			value: val,
			label: val,
			width: w,
			height: h,
			aspectId: arId
		};
		resByValue.set(val, entry);
		var list = resByAspect.get(arId);
		if (list != null) {
			var inserted = false;
			for (i in 0...list.length) {
				var cur = list[i];
				if (entry.width < cur.width || (entry.width == cur.width && entry.height < cur.height)) {
					list.insert(i, entry);
					inserted = true;
					break;
				}
			}
			if (!inserted) {
				list.push(entry);
			}
		}
		return entry;
	}

	function registerDisplaySupportedResolutions(disp:Null<Display>):Void {
		if (disp == null) {
			return;
		}
		var sz = getDisplayNativeSize(disp);
		ensureResolutionEntry(sz.w, sz.h, true);
		if (!isMobile && disp.supportedModes != null) {
			for (m in disp.supportedModes) {
				if (m != null && m.width >= 320 && m.height >= 240 && m.width >= m.height) {
					ensureResolutionEntry(m.width, m.height, true);
				}
			}
		}
	}

	function registerConnectedDisplayResolutions():Void {
		var count = probeDisplayCount();
		for (i in 0...count) {
			registerDisplaySupportedResolutions(System.getDisplay(i));
		}
		registerDisplaySupportedResolutions(getStartupDisplay());
	}

	static function pickLargestFitting(list:Array<ResolutionEntry>, maxW:Int, maxH:Int):ResolutionEntry {
		var best:ResolutionEntry = list[0];
		for (item in list) {
			if (item.width <= maxW && item.height <= maxH) {
				best = item;
			}
		}
		return best;
	}

	function collectDeclaredRefreshRates():Void {
		var seen:Map<Int, Bool> = new Map();
		if (!isMobile) {
			var count = probeDisplayCount();
			for (i in 0...count) {
				recordDisplayRefreshRates(System.getDisplay(i), seen);
			}
			recordDisplayRefreshRates(getStartupDisplay(), seen);
		}
		declaredRefreshRates = [for (hz in seen.keys()) hz];
		declaredRefreshRates.sort(function(a:Int, b:Int):Int return a - b);
		declaredRefreshValues.set("auto", true);
		for (hz in declaredRefreshRates) {
			declaredRefreshValues.set(Std.string(hz), true);
		}
	}

	static function recordDisplayRefreshRates(disp:Null<Display>, out:Map<Int, Bool>):Void {
		if (disp == null) {
			return;
		}
		if (disp.currentMode != null && disp.currentMode.refreshRate > 0) {
			out.set(disp.currentMode.refreshRate, true);
		}
		if (disp.supportedModes != null) {
			for (m in disp.supportedModes) {
				if (m != null && m.refreshRate > 0) {
					out.set(m.refreshRate, true);
				}
			}
		}
	}

	static function formatMonitorLabel(index:Int, disp:Null<Display>):String {
		var rawName = disp != null ? disp.name : null;
		if (rawName != null) {
			var clean = StringTools.trim(rawName);
			if (StringTools.startsWith(clean, "\\\\.\\")) {
				clean = clean.substr(4);
			}
			clean = StringTools.trim(clean);
			var isNumeric = clean.length > 0 && ~/^\d+$/.match(clean);
			if (clean.length > 0 && !isNumeric) {
				if (clean.length > 20) {
					clean = StringTools.trim(clean.substr(0, 20));
				}
				return (index + 1) + ": " + clean;
			}
		}
		return "Monitor " + (index + 1);
	}

	function registerSettings():Void {
		// Default stays visible only while active before the first choice; it is marked derived in onReady.
		displayModeChoice = context.settings.choice("display_mode", "Display Mode",
			"Window presentation mode. Press F11 or Alt+Enter to toggle Fullscreen.", [
				{value: "default", label: "Default"},
				{value: "fullscreen", label: "Fullscreen"},
				{value: "borderless", label: "Borderless"},
				{value: "windowed", label: "Windowed"}
			], "default");

		var dispCount = probeDisplayCount();
		var slotCount = dispCount > MIN_MONITOR_SLOTS ? dispCount : MIN_MONITOR_SLOTS;
		var monitorChoices:Array<Dynamic> = [{value: "auto", label: "Auto"}];
		declaredMonitorLabels.clear();
		for (i in 0...slotCount) {
			var lbl = (i < dispCount) ? formatMonitorLabel(i, System.getDisplay(i)) : ("Monitor " + (i + 1));
			declaredMonitorLabels.set(i, lbl.toUpperCase());
			monitorChoices.push({value: Std.string(i), label: lbl});
		}
		monitorChoice = context.settings.choice("monitor", "Monitor",
			"Target display for Fullscreen, Borderless, and Windowed.", monitorChoices, "auto");

		var allRefreshChoices:Array<Dynamic> = [{value: "auto", label: "Auto"}];
		for (hz in declaredRefreshRates) {
			allRefreshChoices.push({value: Std.string(hz), label: hz + " Hz"});
		}
		refreshRateChoice = context.settings.choice("refresh_rate", "Refresh Rate",
			"Fullscreen refresh rate (Auto or monitor's current Hz keeps desktop mode).", allRefreshChoices, "auto");

		var aspectChoices:Array<Dynamic> = [];
		for (ar in ASPECT_RATIOS) {
			aspectChoices.push({value: ar.value, label: ar.label});
		}
		aspectRatioChoice = context.settings.choice("aspect_ratio", "Aspect Ratio",
			"Aspect ratio used to filter Resolutions and frame the viewport.", aspectChoices, defaultAspectId);

		// Register all resolutions (including connected monitor native sizes) so stored values load safely
		// and Reset All Settings keeps the startup monitor's native aspect ratio & resolution as defaults.
		var allResChoices:Array<Dynamic> = [];
		for (ar in ASPECT_RATIOS) {
			var list = resByAspect.get(ar.value);
			if (list != null) {
				for (entry in list) {
					if (!declaredResValues.exists(entry.value)) {
						declaredResValues.set(entry.value, true);
						allResChoices.push({value: entry.value, label: entry.label});
					}
				}
			}
		}
		resolutionChoice = context.settings.choice("resolution", "Resolution",
			"Sets Windowed size, or render resolution in Fullscreen and Borderless.", allResChoices, defaultResValue);

		viewOptionChoice = context.settings.choice("view_option", "View Option",
			"Viewport scaling: Standard (16:9), Adaptive (FOV), or Stretch.", [
				{value: "standard", label: "Standard"},
				{value: "adaptive", label: "Adaptive"},
				{value: "stretch", label: "Stretch"}
			], "standard");

		keepSideArtFlag = context.settings.flag("keep_side_art", "Side Artwork",
			"Show background side artwork in Standard mode.", true);

		dungeonFovSlider = context.settings.slider("dungeon_fov", "Dungeon FOV",
			"In-dungeon camera field of view (50% to 150%).", 50, 150, 5, 100, 0);

		hudScaleSlider = context.settings.slider("hud_scale", "HUD Scale",
			"In-dungeon HUD size percentage (75% to 125%).", 75, 125, 5, 100, 0);

		hudUltrawideChoice = context.settings.choice("hud_ultrawide", "Ultrawide HUD",
			"Horizontal HUD placement in Extended View on ultrawide.", [
				{value: "center", label: "16:9 Center"},
				{value: "safe_50", label: "Safe (50%)"},
				{value: "safe_75", label: "Wide (75%)"},
				{value: "edges", label: "Full Edges"}
			], "center");

		renderScaleSlider = context.settings.slider("render_scale", "Render Scale",
			"World render resolution (10% to 200%). Keeps HUD and UI sharp.", 10, 200, 10, 100, 0);

		upscalerChoice = context.settings.choice("upscaler_mode", "Upscaler",
			"World GPU filter: AMD FSR 1.0 or FidelityFX CAS (keeps HUD sharp).", [
				{value: "off", label: "Off"},
				{value: "fsr1", label: "AMD FSR 1.0"},
				{value: "cas", label: "FidelityFX CAS"}
			], "off");

		filterPresetChoice = context.settings.choice("filter_preset", "FSR Quality",
			"FSR 1.0 scale tier (33% to 100%), or Custom to use Render Scale.", [
				{value: "ultra_quality", label: "Ultra Quality"},
				{value: "quality", label: "Quality"},
				{value: "balanced", label: "Balanced"},
				{value: "performance", label: "Performance"},
				{value: "ultra_performance", label: "Ultra Performance"},
				{value: "native", label: "Native (100%)"},
				{value: "custom", label: "Custom"}
			], "quality");

		filterSharpnessSlider = context.settings.slider("filter_sharpness", "Sharpness",
			"Sharpening strength (0% to 100%) for FSR 1.0 and CAS.", 0, 100, 5, 80, 0);

		refreshCachedMetrics();

		displayModeChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			lastChangedSettingId = GAME_MODE_SETTING_ID;
			refreshCachedMetrics();
			syncFilterVisibility();
			triggerApply(true);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile();
		});

		monitorChoice.onChange(onMonitorChanged);

		refreshRateChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			refreshCachedMetrics();
			var isFs = displayModeChoice.value == "fullscreen";
			triggerApply(isFs, isFs);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile(null, true);
		});

		aspectRatioChoice.onChange(function(newRatio) {
			if (applyingMonitorProfile) {
				return;
			}
			onAspectRatioChanged(newRatio);
			scheduleChoiceValueFit();
			if (!updatingResolution) {
				saveCurrentMonitorProfile();
			}
		});

		resolutionChoice.onChange(function(newRes) {
			if (applyingMonitorProfile) {
				return;
			}
			onResolutionChanged(newRes);
			scheduleChoiceValueFit();
			if (!updatingResolution) {
				saveCurrentMonitorProfile();
			}
		});

		viewOptionChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			lastChangedSettingId = GAME_VIEW_OPTION_ID;
			refreshCachedMetrics();
			syncFilterVisibility();
			triggerApply(false);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile();
		});

		keepSideArtFlag.onChange(function(val) {
			if (applyingMonitorProfile) {
				return;
			}
			cachedKeepSideArt = val;
			triggerApply(false);
			saveCurrentMonitorProfile();
		});

		dungeonFovSlider.onChange(function(val) {
			if (applyingMonitorProfile) {
				return;
			}
			cachedDungeonFovPct = Math.max(50.0, Math.min(150.0, val));
			triggerApply(false);
			saveCurrentMonitorProfile(null, true);
		});

		hudScaleSlider.onChange(function(val) {
			if (applyingMonitorProfile) {
				return;
			}
			cachedHudScale = Math.max(0.75, Math.min(1.25, val / 100.0));
			triggerApply(false);
			saveCurrentMonitorProfile(null, true);
		});

		hudUltrawideChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			refreshCachedMetrics();
			triggerApply(false);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile();
		});

		renderScaleSlider.onChange(function(val) {
			if (applyingMonitorProfile) {
				return;
			}
			cachedRenderScale = Math.max(0.1, Math.min(2.0, val / 100.0));
			// While AMD FSR 1.0 controls scale via preset, manual Render Scale changes wait until Custom or Off/CAS.
			if (cachedUpscalerMode != "fsr1" || cachedFilterPreset == "custom") {
				triggerApply(false);
			}
			saveCurrentMonitorProfile(null, true);
		});

		upscalerChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			lastChangedSettingId = GAME_UPSCALER_ID;
			refreshCachedMetrics();
			syncFilterVisibility();
			triggerApply(false);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile();
		});

		filterPresetChoice.onChange(function(_) {
			if (applyingMonitorProfile) {
				return;
			}
			lastChangedSettingId = GAME_FILTER_PRESET_ID;
			refreshCachedMetrics();
			syncFilterVisibility();
			triggerApply(false);
			scheduleChoiceValueFit();
			saveCurrentMonitorProfile();
		});

		filterSharpnessSlider.onChange(function(val) {
			if (applyingMonitorProfile) {
				return;
			}
			cachedFilterSharpness = Math.max(0.0, Math.min(100.0, val));
			triggerApply(false);
			saveCurrentMonitorProfile(null, true);
		});
	}

	static function isValidDisplayMode(v:String):Bool {
		return v == "default" || v == "fullscreen" || v == "borderless" || v == "windowed";
	}

	static function isValidViewOption(v:String):Bool {
		return v == "standard" || v == "adaptive" || v == "stretch";
	}

	static function isValidHudUltrawide(v:String):Bool {
		return v == "center" || v == "safe_50" || v == "safe_75" || v == "edges";
	}

	static function isValidUpscalerMode(v:String):Bool {
		return v == "off" || v == "fsr1" || v == "cas";
	}

	static function isValidRefreshRateToken(v:String):Bool {
		if (v == "auto") {
			return true;
		}
		var hz = Std.parseInt(v);
		return hz != null && hz > 0 && Std.string(hz) == v;
	}

	static function clampStep(raw:Dynamic, fallback:Float, minVal:Float, maxVal:Float, step:Float):Float {
		if (raw == null || (!Std.isOfType(raw, Float) && !Std.isOfType(raw, Int))) {
			return fallback;
		}
		var n:Float = Std.parseFloat(Std.string(raw));
		if (Math.isNaN(n)) {
			return fallback;
		}
		var clamped = Math.max(minVal, Math.min(maxVal, n));
		if (step > 0.0) {
			clamped = Math.round(clamped / step) * step;
			clamped = Math.max(minVal, Math.min(maxVal, clamped));
		}
		return clamped;
	}

	function validateMonitorProfile(raw:Dynamic):Null<MonitorProfile> {
		if (raw == null) {
			return null;
		}
		var dmRaw:Dynamic = Reflect.field(raw, "display_mode");
		var rrRaw:Dynamic = Reflect.field(raw, "refresh_rate");
		var arRaw:Dynamic = Reflect.field(raw, "aspect_ratio");
		var resRaw:Dynamic = Reflect.field(raw, "resolution");
		var viewRaw:Dynamic = Reflect.field(raw, "view_option");
		var sideRaw:Dynamic = Reflect.field(raw, "keep_side_art");
		var fovRaw:Dynamic = Reflect.field(raw, "dungeon_fov");
		var hudScaleRaw:Dynamic = Reflect.field(raw, "hud_scale");
		var hudUwRaw:Dynamic = Reflect.field(raw, "hud_ultrawide");
		var rsRaw:Dynamic = Reflect.field(raw, "render_scale");
		var upRaw:Dynamic = Reflect.field(raw, "upscaler_mode");
		var presetRaw:Dynamic = Reflect.field(raw, "filter_preset");
		var sharpRaw:Dynamic = Reflect.field(raw, "filter_sharpness");

		var dm = Std.isOfType(dmRaw, String) && isValidDisplayMode(cast dmRaw) ? (cast dmRaw : String) : displayModeChoice.value;
		var rr = Std.isOfType(rrRaw, String) && isValidRefreshRateToken(cast rrRaw) ? (cast rrRaw : String) : "auto";
		var ar = Std.isOfType(arRaw, String) && aspectFloatById.exists(cast arRaw) ? (cast arRaw : String) : aspectRatioChoice.value;
		var res:String = Std.isOfType(resRaw, String) && resByValue.exists(cast resRaw) && declaredResValues.exists(cast resRaw)
			? (cast resRaw : String) : null;
		if (res != null) {
			var resEntry = resByValue.get(res);
			if (resEntry != null && resEntry.aspectId != ar) {
				if (Std.isOfType(arRaw, String) && aspectFloatById.exists(cast arRaw)) {
					var filtered = resByAspect.get(ar);
					res = (filtered != null && filtered.length > 0) ? pickBestResolution(ar, filtered) : defaultResValue;
				} else {
					ar = resEntry.aspectId;
				}
			}
		} else {
			var filtered = resByAspect.get(ar);
			res = (filtered != null && filtered.length > 0) ? pickBestResolution(ar, filtered) : defaultResValue;
		}

		var view = Std.isOfType(viewRaw, String) && isValidViewOption(cast viewRaw) ? (cast viewRaw : String) : viewOptionChoice.value;
		var keepSide = Std.isOfType(sideRaw, Bool) ? (cast sideRaw : Bool) : keepSideArtFlag.value;
		var dungeonFov = clampStep(fovRaw, 100.0, 50.0, 150.0, 5.0);
		var hudScale = clampStep(hudScaleRaw, hudScaleSlider.value, 75.0, 125.0, 5.0);
		var hudUw = Std.isOfType(hudUwRaw, String) && isValidHudUltrawide(cast hudUwRaw) ? (cast hudUwRaw : String) : hudUltrawideChoice.value;
		var renderScale = clampStep(rsRaw, renderScaleSlider.value, 10.0, 200.0, 10.0);
		var upscaler = Std.isOfType(upRaw, String) && isValidUpscalerMode(cast upRaw) ? (cast upRaw : String) : upscalerChoice.value;
		var preset = Std.isOfType(presetRaw, String) && getPresetInfo(cast presetRaw) != null ? (cast presetRaw : String) : filterPresetChoice.value;
		var sharpness = clampStep(sharpRaw, filterSharpnessSlider.value, 0.0, 100.0, 5.0);

		return {
			display_mode: dm,
			refresh_rate: rr,
			aspect_ratio: ar,
			resolution: res,
			view_option: view,
			keep_side_art: keepSide,
			dungeon_fov: dungeonFov,
			hud_scale: hudScale,
			hud_ultrawide: hudUw,
			render_scale: renderScale,
			upscaler_mode: upscaler,
			filter_preset: preset,
			filter_sharpness: sharpness
		};
	}

	function loadMonitorProfiles():Void {
		monitorProfiles.clear();
		if (context == null) {
			return;
		}
		try {
			var raw:Dynamic = context.load(MONITOR_PROFILES_NAME);
			if (raw == null) {
				return;
			}
			for (key in Reflect.fields(raw)) {
				var valid = validateMonitorProfile(Reflect.field(raw, key));
				if (valid != null) {
					monitorProfiles.set(key, valid);
				}
			}
		} catch (e:Dynamic) {
			context.log("loadMonitorProfiles failed: " + Std.string(e));
		}
	}

	function cancelPendingProfileSave():Void {
		if (!profileSavePending) {
			return;
		}
		profileSavePending = false;
		if (facade != null && facade.stageRef != null) {
			facade.stageRef.removeEventListener(Event.ENTER_FRAME, onDeferredProfileSave);
		}
	}

	function scheduleSaveMonitorProfiles():Void {
		if (facade == null || facade.stageRef == null) {
			saveMonitorProfiles();
			return;
		}
		profileSaveDeadlineMs = Lib.getTimer() + PROFILE_SAVE_DEBOUNCE_MS;
		if (!profileSavePending) {
			profileSavePending = true;
			facade.stageRef.addEventListener(Event.ENTER_FRAME, onDeferredProfileSave, false, -50);
		}
	}

	function onDeferredProfileSave(_:Event):Void {
		if (Lib.getTimer() < profileSaveDeadlineMs) {
			return;
		}
		flushPendingProfileSave();
	}

	function flushPendingProfileSave():Void {
		if (!profileSavePending) {
			return;
		}
		cancelPendingProfileSave();
		saveMonitorProfiles();
	}

	function saveMonitorProfiles():Void {
		cancelPendingProfileSave();
		if (context == null) {
			return;
		}
		try {
			var out:Dynamic = {};
			for (key => prof in monitorProfiles) {
				Reflect.setField(out, key, {
					display_mode: prof.display_mode,
					refresh_rate: prof.refresh_rate,
					aspect_ratio: prof.aspect_ratio,
					resolution: prof.resolution,
					view_option: prof.view_option,
					keep_side_art: prof.keep_side_art,
					dungeon_fov: prof.dungeon_fov,
					hud_scale: prof.hud_scale,
					hud_ultrawide: prof.hud_ultrawide,
					render_scale: prof.render_scale,
					upscaler_mode: prof.upscaler_mode,
					filter_preset: prof.filter_preset,
					filter_sharpness: prof.filter_sharpness
				});
			}
			context.save(MONITOR_PROFILES_NAME, out);
		} catch (e:Dynamic) {
			context.log("saveMonitorProfiles failed: " + Std.string(e));
		}
	}

	function captureCurrentProfile():MonitorProfile {
		return {
			display_mode: displayModeChoice.value,
			refresh_rate: refreshRateChoice.value,
			aspect_ratio: aspectRatioChoice.value,
			resolution: resolutionChoice.value,
			view_option: viewOptionChoice.value,
			keep_side_art: keepSideArtFlag.value,
			dungeon_fov: dungeonFovSlider.value,
			hud_scale: hudScaleSlider.value,
			hud_ultrawide: hudUltrawideChoice.value,
			render_scale: renderScaleSlider.value,
			upscaler_mode: upscalerChoice.value,
			filter_preset: filterPresetChoice.value,
			filter_sharpness: filterSharpnessSlider.value
		};
	}

	function saveCurrentMonitorProfile(?monitorKey:String, debounced:Bool = false):Void {
		if (suppressProfileSave || applyingMonitorProfile || !readyInitialized) {
			return;
		}
		var key = monitorKey != null ? monitorKey : activeMonitorId;
		if (key == null || key.length == 0) {
			key = "auto";
		}
		monitorProfiles.set(key, captureCurrentProfile());
		if (debounced) {
			scheduleSaveMonitorProfiles();
		} else {
			saveMonitorProfiles();
		}
	}

	function applyMonitorProfile(profile:MonitorProfile):Void {
		if (profile == null) {
			return;
		}
		applyingMonitorProfile = true;
		updatingResolution = true;
		try {
			if (isValidDisplayMode(profile.display_mode) && displayModeChoice.value != profile.display_mode) {
				displayModeChoice.value = profile.display_mode;
			}
			var targetRr = (profile.refresh_rate != null && declaredRefreshValues.exists(profile.refresh_rate))
				? profile.refresh_rate : "auto";
			if (refreshRateChoice.value != targetRr) {
				refreshRateChoice.value = targetRr;
			}

			var targetAr = aspectFloatById.exists(profile.aspect_ratio) ? profile.aspect_ratio : aspectRatioChoice.value;
			var targetRes:Null<String> = (resByValue.exists(profile.resolution) && declaredResValues.exists(profile.resolution))
				? profile.resolution : null;
			var resEntry = targetRes != null ? resByValue.get(targetRes) : null;
			if (resEntry != null && resEntry.aspectId != targetAr) {
				var filtered = resByAspect.get(targetAr);
				targetRes = (filtered != null && filtered.length > 0) ? pickBestResolution(targetAr, filtered) : resEntry.value;
			}
			if (targetRes == null) {
				var filtered = resByAspect.get(targetAr);
				targetRes = (filtered != null && filtered.length > 0) ? pickBestResolution(targetAr, filtered) : resolutionChoice.value;
			}

			if (aspectRatioChoice.value != targetAr) {
				aspectRatioChoice.value = targetAr;
			}
			if (resolutionChoice.value != targetRes && declaredResValues.exists(targetRes)) {
				resolutionChoice.value = targetRes;
			}
			lastResByAspect.set(aspectRatioChoice.value, resolutionChoice.value);

			if (isValidViewOption(profile.view_option) && viewOptionChoice.value != profile.view_option) {
				viewOptionChoice.value = profile.view_option;
			}
			if (keepSideArtFlag.value != profile.keep_side_art) {
				keepSideArtFlag.value = profile.keep_side_art;
			}
			var targetFov = clampStep(profile.dungeon_fov, dungeonFovSlider.value, 50.0, 150.0, 5.0);
			if (dungeonFovSlider.value != targetFov) {
				dungeonFovSlider.value = targetFov;
			}
			var targetHudScale = clampStep(profile.hud_scale, hudScaleSlider.value, 75.0, 125.0, 5.0);
			if (hudScaleSlider.value != targetHudScale) {
				hudScaleSlider.value = targetHudScale;
			}
			if (isValidHudUltrawide(profile.hud_ultrawide) && hudUltrawideChoice.value != profile.hud_ultrawide) {
				hudUltrawideChoice.value = profile.hud_ultrawide;
			}
			var targetRenderScale = clampStep(profile.render_scale, renderScaleSlider.value, 10.0, 200.0, 10.0);
			if (renderScaleSlider.value != targetRenderScale) {
				renderScaleSlider.value = targetRenderScale;
			}
			if (isValidUpscalerMode(profile.upscaler_mode) && upscalerChoice.value != profile.upscaler_mode) {
				upscalerChoice.value = profile.upscaler_mode;
			}
			if (getPresetInfo(profile.filter_preset) != null && filterPresetChoice.value != profile.filter_preset) {
				filterPresetChoice.value = profile.filter_preset;
			}
			var targetSharpness = clampStep(profile.filter_sharpness, filterSharpnessSlider.value, 0.0, 100.0, 5.0);
			if (filterSharpnessSlider.value != targetSharpness) {
				filterSharpnessSlider.value = targetSharpness;
			}
		} catch (e:Dynamic) {
			if (context != null) {
				context.log("applyMonitorProfile failed: " + Std.string(e));
			}
		}
		updatingResolution = false;
		applyingMonitorProfile = false;
	}

	function resolveDisplayForMonitorId(monId:String):Null<Display> {
		if (monId != null && monId != "auto") {
			var idx = Std.parseInt(monId);
			if (idx != null && idx >= 0) {
				var d = System.getDisplay(idx);
				if (d != null) {
					return d;
				}
			}
		}
		return getStartupDisplay();
	}

	function detectAndApplyMonitorDefaults(monId:String):Void {
		var disp = resolveDisplayForMonitorId(monId);
		var sz = getDisplayNativeSize(disp);
		var entry = resByValue.get(sz.w + "x" + sz.h);
		var targetAr = entry != null ? entry.aspectId : findClosestAspectId(sz.w, sz.h);
		var targetRes:Null<String> = (entry != null && declaredResValues.exists(entry.value)) ? entry.value : null;
		if (targetRes == null) {
			var filtered = resByAspect.get(targetAr);
			if (filtered != null && filtered.length > 0) {
				var declaredFiltered = [for (it in filtered) if (declaredResValues.exists(it.value)) it];
				if (declaredFiltered.length > 0) {
					targetRes = pickLargestFitting(declaredFiltered, sz.w, sz.h).value;
				}
			}
		}
		if (targetRes == null) {
			targetRes = defaultResValue;
		}
		applyingMonitorProfile = true;
		updatingResolution = true;
		if (refreshRateChoice.value != "auto") {
			refreshRateChoice.value = "auto";
		}
		if (aspectRatioChoice.value != targetAr) {
			aspectRatioChoice.value = targetAr;
		}
		if (resolutionChoice.value != targetRes && declaredResValues.exists(targetRes)) {
			resolutionChoice.value = targetRes;
		}
		lastResByAspect.set(aspectRatioChoice.value, resolutionChoice.value);
		updatingResolution = false;
		applyingMonitorProfile = false;
	}

	function onMonitorChanged(newMon:String):Void {
		if (applyingMonitorProfile) {
			return;
		}
		if (!suppressProfileSave && readyInitialized && activeMonitorId != newMon) {
			monitorProfiles.set(activeMonitorId, captureCurrentProfile());
		}
		activeMonitorId = newMon;
		lastChangedSettingId = GAME_MONITOR_ID;

		if (readyInitialized) {
			var saved = monitorProfiles.get(newMon);
			if (saved != null) {
				applyMonitorProfile(saved);
				updateResolutionChoices(aspectRatioChoice.value, false);
				refreshCachedMetrics();
				if (!isMobile) {
					updateRefreshRateChoices();
				}
				syncFilterVisibility();
				saveMonitorProfiles();
				if (findOpenSettingsPopup() != null) {
					scheduleSettingsListRefresh();
				}
			} else {
				detectAndApplyMonitorDefaults(newMon);
				updateResolutionChoices(aspectRatioChoice.value, false);
				refreshCachedMetrics();
				if (!isMobile) {
					updateRefreshRateChoices();
				}
				syncFilterVisibility();
				monitorProfiles.set(newMon, captureCurrentProfile());
				saveMonitorProfiles();
				if (findOpenSettingsPopup() != null) {
					scheduleSettingsListRefresh();
				}
			}
		} else {
			refreshCachedMetrics();
		}

		triggerApply(true);
		scheduleChoiceValueFit();
	}

	/**
	 * Called from Mod.onReady after DRH-Mod-API has built SettingDefinitions.
	 * Safe place to narrow Resolution choices to the active Aspect Ratio without breaking defaultValue.
	 */
	public function onReady(facade:DBFacade):Void {
		this.facade = facade;

		var ratio = aspectRatioChoice.value;
		var currentRes = resolutionChoice.value;
		var currentEntry = resByValue.get(currentRes);

		// If migrating from an older settings file or mismatched state, match aspect ratio to the stored resolution
		if (currentEntry != null && currentEntry.aspectId != ratio) {
			var fallbackList = resByAspect.get(ratio);
			if (fallbackList != null && !containsValue(fallbackList, currentRes)) {
				updatingResolution = true;
				aspectRatioChoice.value = currentEntry.aspectId;
				updatingResolution = false;
				ratio = currentEntry.aspectId;
			}
		}

		if (upscalerChoice.value != "off" && upscalerChoice.value != "fsr1" && upscalerChoice.value != "cas") {
			upscalerChoice.value = "off";
		}
		if (getPresetInfo(filterPresetChoice.value) == null) {
			filterPresetChoice.value = "quality";
		}

		markDefaultDisplayModeDerived();
		loadMonitorProfiles();
		var startupMonitorId = monitorChoice.value;
		if (!isMobile) {
			updateMonitorChoices();
		}
		activeMonitorId = monitorChoice.value;
		if (monitorChoice.value != startupMonitorId && monitorProfiles.exists(activeMonitorId)) {
			applyMonitorProfile(monitorProfiles.get(activeMonitorId));
			ratio = aspectRatioChoice.value;
			currentRes = resolutionChoice.value;
			currentEntry = resByValue.get(currentRes);
		}
		refreshCachedMetrics();
		updateResolutionChoices(ratio, false);
		if (!isMobile) {
			updateRefreshRateChoices();
		}
		if (currentEntry != null) {
			lastResByAspect.set(ratio, currentRes);
		}
		refreshCachedMetrics();
		syncFilterVisibility();
		monitorProfiles.set(activeMonitorId, captureCurrentProfile());
		saveMonitorProfiles();
		readyInitialized = true;
		attachPopupLayerListener();
		if (!isMobile) {
			attachDisplayListeners();
		}
	}

	public function dispose():Void {
		flushPendingProfileSave();
		detachDisplayListeners();
		restoreFilterCategories();
		restoreResetHooks();
		if (facade != null && facade.stageRef != null) {
			if (pendingListRefresh) {
				facade.stageRef.removeEventListener(Event.ENTER_FRAME, onDeferredListRefresh);
			}
			if (pendingMsoFrames > 0) {
				facade.stageRef.removeEventListener(Event.ENTER_FRAME, onMsoPostOrganize);
			}
			if (choiceValueFitScheduled) {
				facade.stageRef.removeEventListener(Event.ENTER_FRAME, onDeferredChoiceValueFit);
			}
		}
		if (popupLayer != null) {
			popupLayer.removeEventListener(Event.ADDED, onPopupLayerAdded);
			popupLayer = null;
		}
		pendingListRefresh = false;
		pendingMsoFrames = 0;
		choiceValueFitScheduled = false;
		choiceValueBase.clear();
		facade = null;
	}

	function attachPopupLayerListener():Void {
		if (popupLayer != null || facade == null || facade.sceneGraphManager == null) {
			return;
		}
		popupLayer = facade.sceneGraphManager.getLayer(105);
		if (popupLayer != null) {
			popupLayer.addEventListener(Event.ADDED, onPopupLayerAdded);
		}
	}

	function onPopupLayerAdded(_:Event):Void {
		if (findOpenSettingsPopup() != null) {
			ensureResetHook();
		}
		scheduleChoiceValueFit();
	}

	function findOpenSettingsPopup():Dynamic {
		if (facade == null) {
			return null;
		}
		var st:Dynamic = facade.mainStateMachine != null ? facade.mainStateMachine.currentState : null;
		if (st != null) {
			var tsm:Dynamic = Reflect.field(st, "mTownStateMachine");
			if (tsm == null) {
				tsm = Reflect.field(st, "townStateMachine");
			}
			var hs:Dynamic = tsm != null ? Reflect.field(tsm, "mHomeState") : null;
			if (hs != null) {
				var popup:Dynamic = Reflect.field(hs, "mSettingsPopup");
				if (popup != null) {
					return popup;
				}
			}
		}
		return facade.hud != null ? Reflect.field(facade.hud, "mSettingsPopup") : null;
	}

	function getActiveHomeCategory():String {
		for (_ => cat in homeCategories) {
			if (cat != null && cat.length > 0 && cat != HIDDEN_SETTING_CATEGORY) {
				return cat;
			}
		}
		return "mods";
	}

	function restoreFilterCategories():Void {
		if (facade == null || facade.settingsModel == null || facade.settingsModel.catalog == null) {
			return;
		}
		var catalog = facade.settingsModel.catalog;
		for (id => homeCat in homeCategories) {
			var def = catalog.getDefinition(id);
			if (def != null && homeCat != null && def.category == HIDDEN_SETTING_CATEGORY) {
				def.category = homeCat;
			}
		}
	}

	function restoreResetHooks():Void {
		if (hookedResetBtn != null && origResetCallback != null) {
			Reflect.setProperty(hookedResetBtn, "releaseCallback", origResetCallback);
		}
		if (hookedConfirmPopup != null && origConfirmLeftCallback != null) {
			Reflect.setField(hookedConfirmPopup, "mLeftCallback", origConfirmLeftCallback);
		}
		hookedPopup = null;
		hookedResetBtn = null;
		origResetCallback = null;
		hookedConfirmPopup = null;
		origConfirmLeftCallback = null;
	}

	function ensureResetHook():Void {
		var popup = findOpenSettingsPopup();
		if (popup == null) {
			hookedPopup = null;
			hookedResetBtn = null;
			origResetCallback = null;
			hookedConfirmPopup = null;
			origConfirmLeftCallback = null;
			return;
		}
		if (hookedPopup != popup) {
			hookedPopup = popup;
			var resetBtn:Dynamic = Reflect.field(popup, "mResetButton");
			if (resetBtn != null) {
				var origReset:Dynamic = Reflect.getProperty(resetBtn, "releaseCallback");
				hookedResetBtn = resetBtn;
				origResetCallback = origReset;
				var wrappedReset:Void->Void = function():Void {
					if (origReset != null) {
						Reflect.callMethod(popup, origReset, []);
					}
					ensureResetHook();
				};
				Reflect.setProperty(resetBtn, "releaseCallback", wrappedReset);
			}
		}
		var confirmPopup:Dynamic = Reflect.field(popup, "mConfirmResetPopup");
		if (confirmPopup != null && hookedConfirmPopup != confirmPopup) {
			hookedConfirmPopup = confirmPopup;
			var origLeft:Dynamic = Reflect.field(confirmPopup, "mLeftCallback");
			origConfirmLeftCallback = origLeft;
			var wrappedLeft:Void->Void = function():Void {
				restoreFilterCategories();
				suppressProfileSave = true;
				applyingMonitorProfile = true;
				monitorProfiles.clear();
				lastResByAspect.clear();
				if (origLeft != null) {
					Reflect.callMethod(popup, origLeft, []);
				}
				applyingMonitorProfile = false;
				suppressProfileSave = false;
				activeMonitorId = monitorChoice.value;
				updateResolutionChoices(aspectRatioChoice.value, false);
				lastResByAspect.set(aspectRatioChoice.value, resolutionChoice.value);
				refreshCachedMetrics();
				if (!isMobile) {
					updateRefreshRateChoices();
					refreshCachedMetrics();
				}
				syncFilterVisibility();
				saveCurrentMonitorProfile(activeMonitorId);
				triggerApply(true);
				scheduleChoiceValueFit();
			};
			Reflect.setField(confirmPopup, "mLeftCallback", wrappedLeft);
		}
	}

	function scheduleSettingsListRefresh():Void {
		if (pendingListRefresh || facade == null || facade.stageRef == null) {
			return;
		}
		pendingListRefresh = true;
		facade.stageRef.addEventListener(Event.ENTER_FRAME, onDeferredListRefresh, false, -10);
	}

	function scheduleMsoPostOrganize():Void {
		if (facade == null || facade.stageRef == null) {
			return;
		}
		pendingMsoFrames = 2;
		facade.stageRef.removeEventListener(Event.ENTER_FRAME, onMsoPostOrganize);
		facade.stageRef.addEventListener(Event.ENTER_FRAME, onMsoPostOrganize, false, -20);
	}

	function onMsoPostOrganize(_:Event):Void {
		pendingMsoFrames--;
		if (pendingMsoFrames > 0) {
			return;
		}
		if (facade != null && facade.stageRef != null) {
			facade.stageRef.removeEventListener(Event.ENTER_FRAME, onMsoPostOrganize);
		}
		var popup = findOpenSettingsPopup();
		if (popup == null || facade == null) {
			return;
		}
		var list:Dynamic = Reflect.field(popup, "mList");
		if (list == null) {
			return;
		}
		var rows:Dynamic = Reflect.field(list, "mRows");
		if (rows == null) {
			return;
		}
		var len:Int = rows.length;
		for (i in 0...len) {
			var r:Dynamic = rows[i];
			var def:Dynamic = r != null ? Reflect.field(r, "mDefinition") : null;
			if (def != null && Reflect.field(def, "id") == lastChangedSettingId) {
				var scrollFn:Dynamic = Reflect.field(list, "scrollRowIntoView");
				if (scrollFn != null) {
					Reflect.callMethod(list, scrollFn, [r]);
				}
				break;
			}
		}
	}

	static function readScrollY(list:Dynamic):Float {
		if (list == null) {
			return 0.0;
		}
		var scrollPane:Dynamic = Reflect.field(list, "mScrollPane");
		var paneRoot:Dynamic = scrollPane != null ? Reflect.getProperty(scrollPane, "root") : null;
		var rect:Rectangle = paneRoot != null ? Std.downcast(Reflect.getProperty(paneRoot, "scrollRect"), Rectangle) : null;
		if (rect != null && rect.y > 0.0) {
			return rect.y;
		}
		var scrollable = Reflect.field(list, "mScrollable") == true;
		var slider:Dynamic = Reflect.field(list, "mScrollSlider");
		return (scrollable && slider != null) ? Reflect.getProperty(slider, "value") : 0.0;
	}

	function onDeferredListRefresh(_:Event):Void {
		if (facade != null && facade.stageRef != null) {
			facade.stageRef.removeEventListener(Event.ENTER_FRAME, onDeferredListRefresh);
		}
		pendingListRefresh = false;
		if (facade == null) {
			return;
		}
		var popup = findOpenSettingsPopup();
		if (popup == null) {
			return;
		}
		var nav = facade.menuNavigationController;
		if (nav != null) {
			var top = nav.getTopUILayer();
			if (top != "SETTINGS_MENU" && top != "SETTINGS_RESET_CONFIRM_POPUP") {
				return;
			}
		}
		var tabs:Dynamic = Reflect.field(popup, "mTabs");
		var selCat:Dynamic = tabs != null ? Reflect.field(tabs, "mSelectedCategory") : null;
		var homeCat = getActiveHomeCategory();
		if (selCat != homeCat) {
			return;
		}
		var focusedObj:Dynamic = nav != null ? Reflect.getProperty(nav, "focusedUiObject") : null;
		var prevFocusId:String = null;
		if (focusedObj != null) {
			var fDef:Dynamic = Reflect.field(focusedObj, "mDefinition");
			if (fDef != null) {
				prevFocusId = Reflect.field(fDef, "id");
			}
		}
		var list:Dynamic = Reflect.field(popup, "mList");
		var prevScrollY:Float = readScrollY(list);

		// Preserve V21 ModsTab search query across category rebuild.
		var modsTabCls:Dynamic = Type.resolveClass("modding.ModsTab");
		var savedQuery:String = modsTabCls != null ? Reflect.field(modsTabCls, "query") : null;

		var tabCb:Dynamic = tabs != null ? Reflect.field(tabs, "mSelectionCallback") : null;
		if (tabCb != null) {
			tabCb(homeCat);
		} else {
			var onCatFn:Dynamic = Reflect.field(popup, "onCategorySelected");
			if (onCatFn == null) {
				return;
			}
			Reflect.callMethod(popup, onCatFn, [homeCat]);
		}

		if (modsTabCls != null && savedQuery != null && savedQuery.length > 0) {
			var searchRow:Dynamic = Reflect.field(modsTabCls, "search");
			if (searchRow != null) {
				Reflect.setField(modsTabCls, "query", savedQuery);
				var setTextFn:Dynamic = Reflect.field(searchRow, "setText");
				if (setTextFn != null) {
					Reflect.callMethod(searchRow, setTextFn, [savedQuery]);
				}
				var changedFn:Dynamic = Reflect.field(searchRow, "changed");
				if (changedFn != null) {
					changedFn(savedQuery);
				}
			}
		}

		list = Reflect.field(popup, "mList");
		if (list != null) {
			var newScrollable = Reflect.field(list, "mScrollable") == true;
			var newSlider:Dynamic = Reflect.field(list, "mScrollSlider");
			if (newScrollable && newSlider != null && prevScrollY > 0.0) {
				var maxScroll:Float = Reflect.getProperty(newSlider, "minimum");
				var clampedY = Math.max(0.0, Math.min(maxScroll, prevScrollY));
				Reflect.setProperty(newSlider, "valueWithCallback", clampedY);
			}
			var rows:Dynamic = Reflect.field(list, "mRows");
			var targetRow:Dynamic = null;
			var fallbackRow:Dynamic = null;
			if (rows != null) {
				var len:Int = rows.length;
				for (i in 0...len) {
					var r:Dynamic = rows[i];
					var def:Dynamic = r != null ? Reflect.field(r, "mDefinition") : null;
					var defId:String = def != null ? Reflect.field(def, "id") : null;
					if (defId == lastChangedSettingId) {
						targetRow = r;
						break;
					} else if (fallbackRow == null && defId == GAME_UPSCALER_ID) {
						fallbackRow = r;
					}
				}
			}
			if (targetRow == null) {
				targetRow = fallbackRow;
			}
			if (targetRow != null) {
				var scrollFn:Dynamic = Reflect.field(list, "scrollRowIntoView");
				if (scrollFn != null) {
					Reflect.callMethod(list, scrollFn, [targetRow]);
				}
				if (prevFocusId != null && nav != null) {
					nav.setFocusedUiObject(cast targetRow);
				}
			}
		}
		if (context != null && context.isActive("mod_settings_organizer")) {
			scheduleMsoPostOrganize();
		}
		ensureResetHook();
		scheduleChoiceValueFit();
	}

	function scheduleChoiceValueFit():Void {
		if (choiceValueFitScheduled || facade == null || facade.stageRef == null) {
			return;
		}
		choiceValueFitScheduled = true;
		facade.stageRef.addEventListener(Event.ENTER_FRAME, onDeferredChoiceValueFit);
	}

	function onDeferredChoiceValueFit(_:Event):Void {
		choiceValueFitScheduled = false;
		if (facade != null && facade.stageRef != null) {
			facade.stageRef.removeEventListener(Event.ENTER_FRAME, onDeferredChoiceValueFit);
		}
		fitChoiceValueLabels();
	}

	function pruneDetachedChoiceLabels():Void {
		var dead:Array<TextField> = null;
		for (tf in choiceValueBase.keys()) {
			if (tf == null || tf.stage == null) {
				if (dead == null) {
					dead = [];
				}
				dead.push(tf);
			}
		}
		if (dead != null) {
			for (tf in dead) {
				choiceValueBase.remove(tf);
			}
		}
	}

	function fitChoiceValueLabels():Void {
		pruneDetachedChoiceLabels();
		var popup = findOpenSettingsPopup();
		if (popup == null) {
			return;
		}
		ensureResetHook();
		var popupDisp:Dynamic = Reflect.field(popup, "mPopup");
		if (popupDisp != null && Std.isOfType(popupDisp, DisplayObject)) {
			fitChoiceValueLabelsInTree(cast popupDisp);
		} else if (popupLayer != null) {
			fitChoiceValueLabelsInTree(popupLayer);
		}
	}

	function fitChoiceValueLabelsInTree(obj:DisplayObject):Void {
		if (obj == null || !Std.isOfType(obj, DisplayObjectContainer)) {
			return;
		}
		var valObj:Dynamic = Reflect.field(obj, "mValueLabel");
		var downObj:Dynamic = Reflect.field(obj, "mDownArrowClip");
		var upObj:Dynamic = Reflect.field(obj, "mUpArrowClip");
		if (valObj != null && downObj != null && upObj != null
			&& Std.isOfType(valObj, TextField)
			&& Std.isOfType(downObj, DisplayObject)
			&& Std.isOfType(upObj, DisplayObject)) {
			fitChoiceRowValue(cast obj, cast valObj, cast downObj, cast upObj);
			return;
		}
		var container:DisplayObjectContainer = cast obj;
		var count = container.numChildren;
		for (i in 0...count) {
			fitChoiceValueLabelsInTree(container.getChildAt(i));
		}
	}

	function fitChoiceRowValue(row:DisplayObjectContainer, tf:TextField, downClip:DisplayObject, upClip:DisplayObject):Void {
		@:privateAccess {
			var ox:Float = tf.__offsetX;
			var oy:Float = tf.__offsetY;
			if (ox != 0.0 || oy != 0.0) {
				var m = tf.__transform;
				if (m != null) {
					m.tx += m.a * ox + m.c * oy;
					m.ty += m.b * ox + m.d * oy;
				}
				tf.__offsetX = 0.0;
				tf.__offsetY = 0.0;
				tf.__setTransformDirty();
				tf.__setRenderDirty();
			}
		}

		var base = choiceValueBase.get(tf);
		if (base == null) {
			tf.scaleX = 1.0;
			tf.scaleY = 1.0;
			base = {
				x: tf.x,
				y: tf.y,
				w: tf.width,
				h: tf.height
			};
			choiceValueBase.set(tf, base);
		}

		tf.scaleX = 1.0;
		tf.scaleY = 1.0;
		tf.width = base.w;
		tf.x = base.x;
		tf.y = base.y;

		var downBounds = downClip.getBounds(row);
		var upBounds = upClip.getBounds(row);
		var leftLimit = downBounds.right + 4.0;
		var rightLimit = upBounds.left - 4.0;
		var availW = rightLimit - leftLimit;
		var hasValidArrows = downClip.width > 0 && upClip.width > 0 && availW > 20.0;
		var maxW = hasValidArrows ? availW : base.w;
		var centerX = hasValidArrows ? (leftLimit + rightLimit) * 0.5 : (base.x + base.w * 0.5);

		var needW = tf.textWidth + 6.0;
		if (needW > maxW || needW > base.w) {
			var scale = (needW > maxW && maxW > 0) ? Math.max(0.6, maxW / needW) : 1.0;
			var boxW = Math.max(base.w, needW);
			tf.width = boxW;
			tf.scaleX = scale;
			tf.scaleY = scale;
			tf.x = centerX - (boxW * scale) * 0.5;
			tf.y = base.y + (base.h * (1.0 - scale)) * 0.5;
		}
	}

	function getPresetInfo(id:String):{label:String, scale:Float, pct:Int} {
		return switch (id) {
			case "ultra_quality": {label: "Ultra Quality", scale: 1.0 / 1.3, pct: 77};
			case "quality": {label: "Quality", scale: 1.0 / 1.5, pct: 67};
			case "balanced": {label: "Balanced", scale: 1.0 / 1.7, pct: 59};
			case "performance": {label: "Performance", scale: 0.5, pct: 50};
			case "ultra_performance": {label: "Ultra Performance", scale: 1.0 / 3.0, pct: 33};
			case "native": {label: "Native", scale: 1.0, pct: 100};
			case "custom": {label: "Custom", scale: -1.0, pct: Math.round(cachedRenderScale * 100)};
			default: null;
		}
	}

	function attachDisplayListeners():Void {
		if (displayListenersAttached) {
			return;
		}
		displayListenersAttached = true;
		Display.onConnect.add(onDisplayConnected);
		Display.onDisconnect.add(onDisplayDisconnected);
		Display.onMove.add(onDisplayMoved);
	}

	function detachDisplayListeners():Void {
		if (!displayListenersAttached) {
			return;
		}
		displayListenersAttached = false;
		Display.onConnect.remove(onDisplayConnected);
		Display.onDisconnect.remove(onDisplayDisconnected);
		Display.onMove.remove(onDisplayMoved);
	}

	function handleDisplayTopologyChange():Void {
		if (!exclusiveModeLocked) {
			recordConnectedDesktopModes(true);
		}
		var prev = monitorChoice.value;
		updateMonitorChoices();
		refreshCachedMetrics();
		updateRefreshRateChoices();
		if (readyInitialized && monitorChoice.value == prev) {
			triggerApply(true);
		}
	}

	function onDisplayConnected(_:Display):Void {
		handleDisplayTopologyChange();
	}

	function onDisplayDisconnected(_:Int):Void {
		handleDisplayTopologyChange();
	}

	function onDisplayMoved(_:Int):Void {
		handleDisplayTopologyChange();
	}

	static function probeDisplayCount():Int {
		var n = System.numDisplays;
		if (n > 0) {
			return n;
		}
		var count = 0;
		while (count < 32 && System.getDisplay(count) != null) {
			count++;
		}
		return count > 0 ? count : 1;
	}

	function updateMonitorChoices():Void {
		var count = probeDisplayCount();

		if (monitorChoice.value != "auto") {
			var idx = Std.parseInt(monitorChoice.value);
			if (idx == null || idx < 0 || idx >= count || !declaredMonitorLabels.exists(idx)) {
				monitorChoice.value = "auto";
			}
		}

		if (facade != null && facade.settingsModel != null && facade.settingsModel.catalog != null) {
			var def:SettingDefinition = facade.settingsModel.catalog.getDefinition(GAME_MONITOR_ID);
			if (def != null && def.choices != null) {
				def.choices.length = 0;
				def.choices.push(new SettingChoice("AUTO", null, null, false));
				for (i in 0...count) {
					var lbl = declaredMonitorLabels.get(i);
					if (lbl != null) {
						def.choices.push(new SettingChoice(lbl, null, null, false));
					}
				}
			}
		}
	}

	function updateRefreshRateChoices():Void {
		var disp = resolveDisplayForMonitorId(activeMonitorId);
		var natSz = getDisplayNativeSize(disp);
		var matched:Map<Int, Bool> = new Map();
		var allModes:Map<Int, Bool> = new Map();
		if (disp != null && disp.supportedModes != null) {
			for (m in disp.supportedModes) {
				if (m == null || m.refreshRate <= 0) {
					continue;
				}
				if (declaredRefreshValues.exists(Std.string(m.refreshRate))) {
					allModes.set(m.refreshRate, true);
					if ((m.width == natSz.w && m.height == natSz.h) || (m.width == cachedWidth && m.height == cachedHeight)) {
						matched.set(m.refreshRate, true);
					}
				}
			}
		}
		var activeRates:Array<Int> = [for (hz in matched.keys()) hz];
		if (activeRates.length == 0) {
			activeRates = [for (hz in allModes.keys()) hz];
		}
		if (activeRates.length == 0 && disp != null && disp.currentMode != null && disp.currentMode.refreshRate > 0) {
			var curHz = disp.currentMode.refreshRate;
			if (declaredRefreshValues.exists(Std.string(curHz))) {
				activeRates.push(curHz);
			}
		}
		activeRates.sort(function(a:Int, b:Int):Int return a - b);

		if (refreshRateChoice != null && refreshRateChoice.value != "auto" && activeRates.length > 0) {
			var curParsed = Std.parseInt(refreshRateChoice.value);
			if (curParsed == null || activeRates.indexOf(curParsed) < 0) {
				var prevApplying = applyingMonitorProfile;
				applyingMonitorProfile = true;
				refreshRateChoice.value = "auto";
				applyingMonitorProfile = prevApplying;
			}
		}

		if (facade != null && facade.settingsModel != null && facade.settingsModel.catalog != null) {
			var def:SettingDefinition = facade.settingsModel.catalog.getDefinition(GAME_REFRESH_RATE_ID);
			if (def != null && def.choices != null) {
				def.choices.length = 0;
				def.choices.push(new SettingChoice("AUTO", null, null, false));
				for (hz in activeRates) {
					def.choices.push(new SettingChoice(hz + " HZ", null, null, false));
				}
			}
		}
		cachedRefreshRate = (refreshRateChoice != null && declaredRefreshValues.exists(refreshRateChoice.value))
			? refreshRateChoice.value : "auto";
	}

	function setSettingVisible(catalog:Dynamic, id:String, visible:Bool):Bool {
		var def:SettingDefinition = catalog.getDefinition(id);
		if (def == null) {
			return false;
		}
		var homeCat = homeCategories.get(id);
		if (homeCat == null && def.category != HIDDEN_SETTING_CATEGORY) {
			homeCat = def.category;
			homeCategories.set(id, homeCat);
		}
		var targetCat = visible ? (homeCat != null ? homeCat : "mods") : HIDDEN_SETTING_CATEGORY;
		if (def.category != targetCat) {
			def.category = targetCat;
			return true;
		}
		return false;
	}

	function syncFilterVisibility():Void {
		if (facade == null || facade.settingsModel == null || facade.settingsModel.catalog == null) {
			return;
		}
		var catalog = facade.settingsModel.catalog;
		var visChanged = false;

		var showDesktop = !isMobile;
		var isFullscreen = displayModeChoice != null && displayModeChoice.value == "fullscreen";
		if (setSettingVisible(catalog, GAME_MODE_SETTING_ID, showDesktop)) visChanged = true;
		if (setSettingVisible(catalog, GAME_MONITOR_ID, showDesktop)) visChanged = true;
		if (setSettingVisible(catalog, GAME_REFRESH_RATE_ID, showDesktop && isFullscreen)) visChanged = true;
		if (setSettingVisible(catalog, GAME_ASPECT_RATIO_ID, showDesktop)) visChanged = true;
		if (setSettingVisible(catalog, GAME_RES_SETTING_ID, showDesktop)) visChanged = true;

		var isStandard = viewOptionChoice != null && viewOptionChoice.value == "standard";
		if (setSettingVisible(catalog, GAME_SIDE_ART_ID, isStandard)) visChanged = true;
		if (setSettingVisible(catalog, GAME_HUD_ULTRAWIDE_ID, !isStandard)) visChanged = true;

		var hideRenderScale = (cachedUpscalerMode == "fsr1" && cachedFilterPreset != "custom");
		if (setSettingVisible(catalog, GAME_RENDER_SCALE_ID, !hideRenderScale)) visChanged = true;
		if (setSettingVisible(catalog, GAME_FILTER_PRESET_ID, cachedUpscalerMode == "fsr1")) visChanged = true;
		if (setSettingVisible(catalog, GAME_SHARPNESS_ID, cachedUpscalerMode == "fsr1" || cachedUpscalerMode == "cas")) visChanged = true;

		if (readyInitialized && visChanged && findOpenSettingsPopup() != null) {
			scheduleSettingsListRefresh();
		}
	}

	function markDefaultDisplayModeDerived():Void {
		if (facade == null || facade.settingsModel == null || facade.settingsModel.catalog == null) {
			return;
		}
		var def:SettingDefinition = facade.settingsModel.catalog.getDefinition(GAME_MODE_SETTING_ID);
		if (def != null && def.choices != null) {
			for (i in 0...def.choices.length) {
				var ch:SettingChoice = def.choices[i];
				if (ch != null && Std.string(ch.value).toUpperCase() == "DEFAULT") {
					ch.derived = true;
				}
			}
		}
	}

	function onAspectRatioChanged(newRatio:String):Void {
		if (updatingResolution) {
			refreshCachedMetrics();
			syncFilterVisibility();
			return;
		}
		updateResolutionChoices(newRatio, true);
		refreshCachedMetrics();
		if (!isMobile) {
			updateRefreshRateChoices();
		}
		syncFilterVisibility();
	}

	function onResolutionChanged(newRes:String):Void {
		var entry = resByValue.get(newRes);
		if (entry != null) {
			lastResByAspect.set(entry.aspectId, newRes);
			if (!updatingResolution && entry.aspectId != aspectRatioChoice.value) {
				updatingResolution = true;
				aspectRatioChoice.value = entry.aspectId;
				updateResolutionChoices(entry.aspectId, false);
				updatingResolution = false;
			}
		}
		refreshCachedMetrics();
		if (!isMobile) {
			updateRefreshRateChoices();
		}
		syncFilterVisibility();
		// Always reconfigure window if in Windowed (or Fullscreen with explicit Hz), and always refresh viewport/backbuffer.
		var mode = displayModeChoice.value;
		triggerApply(mode == "windowed" || (mode == "fullscreen" && refreshRateChoice.value != "auto"));
	}

	function updateResolutionChoices(ratio:String, pickBest:Bool):Void {
		var filtered = resByAspect.get(ratio);
		if (filtered == null || filtered.length == 0) {
			return;
		}

		// Filter visible menu choices on the game's SettingDefinition without touching private Choice internals.
		if (facade != null && facade.settingsModel != null) {
			var def:SettingDefinition = facade.settingsModel.catalog.getDefinition(GAME_RES_SETTING_ID);
			if (def != null && def.choices != null) {
				def.choices.length = 0;
				for (item in filtered) {
					if (declaredResValues.exists(item.value)) {
						def.choices.push(new SettingChoice(item.label.toUpperCase(), null, null, false));
					}
				}
			}
		}

		if (!pickBest) {
			return;
		}

		var current = resolutionChoice.value;
		if (containsValue(filtered, current)) {
			refreshCachedMetrics();
			triggerApply(displayModeChoice.value == "windowed");
			return;
		}

		var nextRes = pickBestResolution(ratio, filtered);
		if (nextRes != current && declaredResValues.exists(nextRes)) {
			updatingResolution = true;
			resolutionChoice.value = nextRes;
			updatingResolution = false;
			// Note: Choice.set_value triggers resolutionChoice.onChange synchronously before returning,
			// which already called triggerApply(mode == "windowed").
		} else {
			refreshCachedMetrics();
			triggerApply(displayModeChoice.value == "windowed");
		}
	}

	function getTargetMonitorSize():{w:Int, h:Int} {
		var disp:Display = null;
		if (cachedMonitorIndex >= 0) {
			disp = System.getDisplay(cachedMonitorIndex);
		}
		if (disp == null && facade != null && facade.stageRef != null && facade.stageRef.window != null) {
			disp = facade.stageRef.window.display;
		}
		return getDisplayNativeSize(disp);
	}

	function pickBestResolution(ratio:String, filtered:Array<ResolutionEntry>):String {
		var declaredFiltered = [for (item in filtered) if (declaredResValues.exists(item.value)) item];
		var pool = declaredFiltered.length > 0 ? declaredFiltered : filtered;

		var remembered = lastResByAspect.get(ratio);
		if (remembered != null && containsValue(pool, remembered)) {
			return remembered;
		}

		var monSize = getTargetMonitorSize();
		var monVal = monSize.w + "x" + monSize.h;
		if (containsValue(pool, monVal)) {
			return monVal;
		}

		var defaultPref = switch (ratio) {
			case "16:9": "1920x1080";
			case "16:10": "1920x1200";
			case "21:9": "2560x1080";
			case "4:3": "1024x768";
			case "32:9": "3840x1080";
			case "5:4": "1280x1024";
			case "3:2": "2160x1440";
			case "1:1": "720x720";
			default: pool[0].value;
		};

		var maxW = monSize.w;
		var maxH = monSize.h;

		var prefEntry = resByValue.get(defaultPref);
		if (prefEntry != null && containsValue(pool, defaultPref) && prefEntry.width <= maxW && prefEntry.height <= maxH) {
			return defaultPref;
		}

		return pickLargestFitting(pool, maxW, maxH).value;
	}

	inline function containsValue(list:Array<ResolutionEntry>, value:String):Bool {
		var found = false;
		for (item in list) {
			if (item.value == value) {
				found = true;
				break;
			}
		}
		return found;
	}

	function refreshCachedMetrics():Void {
		cachedMonitorId = monitorChoice != null ? monitorChoice.value : "auto";
		var parsedIdx = cachedMonitorId == "auto" ? null : Std.parseInt(cachedMonitorId);
		cachedMonitorIndex = (parsedIdx != null && parsedIdx >= 0) ? parsedIdx : -1;
		cachedRefreshRate = (refreshRateChoice != null && declaredRefreshValues.exists(refreshRateChoice.value))
			? refreshRateChoice.value : "auto";

		var resVal = resolutionChoice != null ? resolutionChoice.value : defaultResValue;
		var entry = resByValue.get(resVal);
		if (entry == null) {
			entry = resByValue.get(defaultResValue);
		}
		if (entry != null) {
			cachedWidth = entry.width;
			cachedHeight = entry.height;
		} else {
			var mon = getTargetMonitorSize();
			cachedWidth = mon.w;
			cachedHeight = mon.h;
		}

		// Use the selected resolution's exact aspect ratio when available so non-exact ratios like 3440x1440 or 1366x768
		// fill their native aspect cleanly without a pixel mismatch triggering offscreen/backbuffer scaling.
		var ratioVal = aspectFloatById.get(aspectRatioChoice.value);
		cachedAspect = (cachedWidth > 0 && cachedHeight > 0)
			? (cachedWidth / cachedHeight)
			: (ratioVal != null ? ratioVal : (16.0 / 9.0));
		cachedKeepSideArt = keepSideArtFlag != null ? keepSideArtFlag.value : true;
		cachedDungeonFovPct = dungeonFovSlider != null ? Math.max(50.0, Math.min(150.0, dungeonFovSlider.value)) : 100.0;
		cachedHudScale = hudScaleSlider != null ? Math.max(0.75, Math.min(1.25, hudScaleSlider.value / 100.0)) : 1.0;
		cachedHudUltrawide = hudUltrawideChoice != null ? hudUltrawideChoice.value : "center";
		cachedHudSpreadRatio = switch (cachedHudUltrawide) {
			case "safe_50": 0.5;
			case "safe_75": 0.75;
			case "edges": 1.0;
			default: 0.0;
		};
		cachedRenderScale = Math.max(0.1, Math.min(2.0, renderScaleSlider.value / 100.0));
		var rawMode = upscalerChoice != null ? upscalerChoice.value : "off";
		cachedUpscalerMode = (rawMode == "fsr1" || rawMode == "cas") ? rawMode : "off";
		var rawPreset = filterPresetChoice != null ? filterPresetChoice.value : "quality";
		cachedFilterPreset = getPresetInfo(rawPreset) != null ? rawPreset : "quality";
		cachedFilterSharpness = filterSharpnessSlider != null ? Math.max(0.0, Math.min(100.0, filterSharpnessSlider.value)) : 80.0;
	}

	inline function triggerApply(reconfigureWindow:Bool, debounceRefresh:Bool = false):Void {
		if (readyInitialized && onScheduleApply != null) {
			onScheduleApply(reconfigureWindow, debounceRefresh);
		}
	}

	public inline function getDisplayMode():String {
		return displayModeChoice.value;
	}

	public function setDisplayMode(mode:String):Void {
		if (displayModeChoice.value != mode) {
			displayModeChoice.value = mode;
		}
	}

	public inline function getMonitorId():String {
		return cachedMonitorId;
	}

	public inline function getMonitorIndex():Int {
		return cachedMonitorIndex;
	}

	public inline function getRefreshRate():String {
		return cachedRefreshRate;
	}

	public inline function getAspectRatioId():String {
		return aspectRatioChoice.value;
	}

	public inline function getAspectRatioFloat():Float {
		return cachedAspect;
	}

	public inline function getResolutionWidth():Int {
		return cachedWidth;
	}

	public inline function getResolutionHeight():Int {
		return cachedHeight;
	}

	public inline function getViewOption():String {
		return viewOptionChoice.value;
	}

	public inline function getKeepSideArt():Bool {
		return cachedKeepSideArt;
	}

	public inline function getDungeonFov():Float {
		return cachedDungeonFovPct;
	}

	public inline function getHudScale():Float {
		return cachedHudScale;
	}

	public inline function getHudUltrawideSpread():Float {
		return cachedHudSpreadRatio;
	}

	public inline function getRenderScale():Float {
		return cachedRenderScale;
	}

	public function getEffectiveRenderScale():Float {
		if (cachedUpscalerMode == "fsr1") {
			var info = getPresetInfo(cachedFilterPreset);
			if (info != null && info.scale > 0) {
				return info.scale;
			}
		}
		return cachedRenderScale;
	}

	public inline function getUpscalerMode():String {
		return cachedUpscalerMode;
	}

	public inline function getFilterPreset():String {
		return cachedFilterPreset;
	}

	public inline function getFilterSharpness():Float {
		return cachedFilterSharpness;
	}
}
