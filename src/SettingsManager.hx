package mods.display_tweaks;

import facade.DBFacade;
import mods.api.Context;
import mods.api.settings.Choice;
import mods.api.settings.Slider;
import settings.model.SettingChoice;
import settings.model.SettingDefinition;

typedef ResolutionEntry = {
	var value:String;
	var label:String;
	var width:Int;
	var height:Int;
	var aspectId:String;
}

class SettingsManager {
	static inline final GAME_RES_SETTING_ID = "mods.display_tweaks.resolution";

	static final ASPECT_RATIOS:Array<{value:String, label:String, ratio:Float}> = [
		{value: "16:9", label: "16:9", ratio: 16.0 / 9.0},
		{value: "16:10", label: "16:10", ratio: 16.0 / 10.0},
		{value: "4:3", label: "4:3", ratio: 4.0 / 3.0},
		{value: "21:9", label: "21:9", ratio: 21.0 / 9.0},
		{value: "32:9", label: "32:9", ratio: 32.0 / 9.0},
		{value: "1:1", label: "1:1", ratio: 1.0}
	];

	static final ALL_RESOLUTIONS:Array<ResolutionEntry> = [
		// 16:9
		{value: "1280x720", label: "1280x720", width: 1280, height: 720, aspectId: "16:9"},
		{value: "1366x768", label: "1366x768", width: 1366, height: 768, aspectId: "16:9"},
		{value: "1600x900", label: "1600x900", width: 1600, height: 900, aspectId: "16:9"},
		{value: "1920x1080", label: "1920x1080", width: 1920, height: 1080, aspectId: "16:9"},
		{value: "2560x1440", label: "2560x1440", width: 2560, height: 1440, aspectId: "16:9"},
		{value: "3840x2160", label: "3840x2160", width: 3840, height: 2160, aspectId: "16:9"},
		// 16:10
		{value: "1280x800", label: "1280x800", width: 1280, height: 800, aspectId: "16:10"},
		{value: "1440x900", label: "1440x900", width: 1440, height: 900, aspectId: "16:10"},
		{value: "1680x1050", label: "1680x1050", width: 1680, height: 1050, aspectId: "16:10"},
		{value: "1920x1200", label: "1920x1200", width: 1920, height: 1200, aspectId: "16:10"},
		{value: "2560x1600", label: "2560x1600", width: 2560, height: 1600, aspectId: "16:10"},
		// 4:3
		{value: "800x600", label: "800x600", width: 800, height: 600, aspectId: "4:3"},
		{value: "1024x768", label: "1024x768", width: 1024, height: 768, aspectId: "4:3"},
		{value: "1152x864", label: "1152x864", width: 1152, height: 864, aspectId: "4:3"},
		{value: "1280x960", label: "1280x960", width: 1280, height: 960, aspectId: "4:3"},
		{value: "1440x1080", label: "1440x1080", width: 1440, height: 1080, aspectId: "4:3"},
		{value: "1600x1200", label: "1600x1200", width: 1600, height: 1200, aspectId: "4:3"},
		// 21:9
		{value: "1680x720", label: "1680x720", width: 1680, height: 720, aspectId: "21:9"},
		{value: "2560x1080", label: "2560x1080", width: 2560, height: 1080, aspectId: "21:9"},
		{value: "3440x1440", label: "3440x1440", width: 3440, height: 1440, aspectId: "21:9"},
		{value: "3840x1600", label: "3840x1600", width: 3840, height: 1600, aspectId: "21:9"},
		// 32:9
		{value: "1920x540", label: "1920x540", width: 1920, height: 540, aspectId: "32:9"},
		{value: "2560x720", label: "2560x720", width: 2560, height: 720, aspectId: "32:9"},
		{value: "3840x1080", label: "3840x1080", width: 3840, height: 1080, aspectId: "32:9"},
		{value: "5120x1440", label: "5120x1440", width: 5120, height: 1440, aspectId: "32:9"},
		// 1:1
		{value: "600x600", label: "600x600", width: 600, height: 600, aspectId: "1:1"},
		{value: "720x720", label: "720x720", width: 720, height: 720, aspectId: "1:1"},
		{value: "900x900", label: "900x900", width: 900, height: 900, aspectId: "1:1"},
		{value: "1080x1080", label: "1080x1080", width: 1080, height: 1080, aspectId: "1:1"},
		{value: "1440x1440", label: "1440x1440", width: 1440, height: 1440, aspectId: "1:1"}
	];

	var context:Context;
	var onScheduleApply:Bool->Void;

	var displayModeChoice:Choice;
	var aspectRatioChoice:Choice;
	var resolutionChoice:Choice;
	var viewOptionChoice:Choice;
	var renderScaleSlider:Slider;

	var facade:DBFacade;
	var resByValue:Map<String, ResolutionEntry>;
	var resByAspect:Map<String, Array<ResolutionEntry>>;
	var aspectFloatById:Map<String, Float>;
	var lastResByAspect:Map<String, String>;

	var cachedWidth:Int = 1920;
	var cachedHeight:Int = 1080;
	var cachedAspect:Float = 16.0 / 9.0;
	var cachedRenderScale:Float = 1.0;

	var updatingResolution:Bool = false;
	var readyInitialized:Bool = false;

	public function new(context:Context, onScheduleApply:Bool->Void) {
		this.context = context;
		this.onScheduleApply = onScheduleApply;

		resByValue = new Map<String, ResolutionEntry>();
		resByAspect = new Map<String, Array<ResolutionEntry>>();
		aspectFloatById = new Map<String, Float>();
		lastResByAspect = new Map<String, String>();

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

		registerSettings();
	}

	function registerSettings():Void {
		// Exact order requested: Fullscreen, Borderless, Windowed
		displayModeChoice = context.settings.choice("display_mode", "Display Mode",
			"Window presentation mode (toggle Fullscreen with F11 or Alt+Enter).", [
				{value: "fullscreen", label: "Fullscreen"},
				{value: "borderless", label: "Borderless"},
				{value: "windowed", label: "Windowed"}
			], "borderless");

		var aspectChoices:Array<Dynamic> = [];
		for (ar in ASPECT_RATIOS) {
			aspectChoices.push({value: ar.value, label: ar.label});
		}
		aspectRatioChoice = context.settings.choice("aspect_ratio", "Aspect Ratio",
			"Target aspect ratio used to filter Resolution options and frame Fullscreen.", aspectChoices, "16:9");

		// Register ALL resolutions here so stored values load safely and Reset All Settings keeps "1920X1080" as defaultValue.
		var allResChoices:Array<Dynamic> = [];
		for (entry in ALL_RESOLUTIONS) {
			allResChoices.push({value: entry.value, label: entry.label});
		}
		resolutionChoice = context.settings.choice("resolution", "Resolution",
			"Resolution filtered by Aspect Ratio. Applies to Windowed size and Fullscreen internal/aspect framing.", allResChoices, "1920x1080");

		viewOptionChoice = context.settings.choice("view_option", "View Option",
			"How gameplay scales inside the frame: Standard (16:9), Adaptive (Expand FOV), or Stretch.", [
				{value: "standard", label: "Standard"},
				{value: "adaptive", label: "Adaptive"},
				{value: "stretch", label: "Stretch"}
			], "standard");

		renderScaleSlider = context.settings.slider("render_scale", "Render Scale",
			"World render resolution percentage (10% to 200%). HUD and Flash UI stay crisp at native resolution.", 10, 200, 10, 100, 0);

		refreshCachedMetrics();

		displayModeChoice.onChange(function(_) {
			triggerApply(true);
		});

		aspectRatioChoice.onChange(function(newRatio) {
			onAspectRatioChanged(newRatio);
		});

		resolutionChoice.onChange(function(newRes) {
			onResolutionChanged(newRes);
		});

		viewOptionChoice.onChange(function(_) {
			triggerApply(false);
		});

		renderScaleSlider.onChange(function(val) {
			cachedRenderScale = Math.max(0.1, Math.min(2.0, val / 100.0));
			triggerApply(false);
		});
	}

	/**
	 * Called from Mod.onReady after DRH-Mod-API has built SettingDefinitions.
	 * Safe place to narrow Resolution choices to the active Aspect Ratio without breaking defaultValue.
	 */
	public function onReady(facade:DBFacade):Void {
		this.facade = facade;
		readyInitialized = true;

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

		updateResolutionChoices(ratio, false);
		if (currentEntry != null) {
			lastResByAspect.set(ratio, currentRes);
		}
		refreshCachedMetrics();
	}

	function onAspectRatioChanged(newRatio:String):Void {
		if (updatingResolution) {
			refreshCachedMetrics();
			return;
		}
		updateResolutionChoices(newRatio, true);
		refreshCachedMetrics();
	}

	function onResolutionChanged(newRes:String):Void {
		var entry = resByValue.get(newRes);
		if (entry != null) {
			lastResByAspect.set(entry.aspectId, newRes);
		}
		refreshCachedMetrics();
		// Always reconfigure window if in Windowed, and always refresh viewport/backbuffer (handles Fullscreen too)
		var mode = displayModeChoice.value;
		triggerApply(mode == "windowed");
	}

	function updateResolutionChoices(ratio:String, pickBest:Bool):Void {
		var filtered = resByAspect.get(ratio);
		if (filtered == null || filtered.length == 0) {
			return;
		}

		var entryObj:Dynamic = Reflect.field(resolutionChoice, "entry");
		if (entryObj != null) {
			var values:Array<String> = [];
			var labels:Array<String> = [];
			for (item in filtered) {
				values.push(item.value);
				labels.push(item.label.toUpperCase());
			}
			Reflect.setField(entryObj, "values", values);
			Reflect.setField(entryObj, "labels", labels);
		}

		if (facade != null && facade.settingsModel != null) {
			var def:SettingDefinition = facade.settingsModel.catalog.getDefinition(GAME_RES_SETTING_ID);
			if (def != null && def.choices != null) {
				def.choices.length = 0;
				for (item in filtered) {
					def.choices.push(new SettingChoice(item.label.toUpperCase(), null, null, false));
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
		if (nextRes != current) {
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

	function pickBestResolution(ratio:String, filtered:Array<ResolutionEntry>):String {
		var remembered = lastResByAspect.get(ratio);
		if (remembered != null && containsValue(filtered, remembered)) {
			return remembered;
		}

		var defaultPref = switch (ratio) {
			case "16:9": "1920x1080";
			case "16:10": "1920x1200";
			case "4:3": "1024x768";
			case "21:9": "2560x1080";
			case "32:9": "3840x1080";
			case "1:1": "720x720";
			default: filtered[0].value;
		};

		// Clamp preference to current monitor bounds so Windowed defaults never exceed desktop
		var maxW = 1920;
		var maxH = 1080;
		if (facade != null && facade.stageRef != null && facade.stageRef.window != null && facade.stageRef.window.display != null) {
			var bounds = facade.stageRef.window.display.bounds;
			if (bounds != null && bounds.width > 0 && bounds.height > 0) {
				maxW = Std.int(bounds.width);
				maxH = Std.int(bounds.height);
			}
		}

		var prefEntry = resByValue.get(defaultPref);
		if (prefEntry != null && prefEntry.width <= maxW && prefEntry.height <= maxH) {
			return defaultPref;
		}

		var best:ResolutionEntry = filtered[0];
		for (item in filtered) {
			if (item.width <= maxW && item.height <= maxH) {
				best = item;
			}
		}
		return best.value;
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
		var entry = resByValue.get(resolutionChoice.value);
		if (entry != null) {
			cachedWidth = entry.width;
			cachedHeight = entry.height;
		} else {
			cachedWidth = 1920;
			cachedHeight = 1080;
		}

		var ratioVal = aspectFloatById.get(aspectRatioChoice.value);
		cachedAspect = ratioVal != null ? ratioVal : (cachedWidth / cachedHeight);
		cachedRenderScale = Math.max(0.1, Math.min(2.0, renderScaleSlider.value / 100.0));
	}

	inline function triggerApply(reconfigureWindow:Bool):Void {
		if (readyInitialized && onScheduleApply != null) {
			onScheduleApply(reconfigureWindow);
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

	public inline function getRenderScale():Float {
		return cachedRenderScale;
	}
}
