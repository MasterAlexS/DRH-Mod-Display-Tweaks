package mods.display_tweaks;

import brain.camera.Camera;
import brain.clock.GameClock;
import brain.render.tweens.TweenHandle;
import brain.workLoop.Task;
import distributedObjects.DistributedDungeonFloor;
import dungeon.DungeonFloorFactory;
import dungeon.Tile;
import dungeon.TileFactory;
import dungeon.TileGrid;
import facade.DBFacade;
import generatedCode.DungeonTileUsage;
import lime.app.Application;
import lime.system.Orientation;
import openfl.Vector;
import openfl.display.Bitmap;
import openfl.display.BitmapData;
import openfl.display.DisplayObject;
import openfl.display.DisplayObjectContainer;
import openfl.display.Graphics;
import openfl.display.MovieClip;
import openfl.display.OpenGLRenderer;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.display.Stage3D;
import openfl.display3D.Context3D;
import openfl.display3D.VertexBuffer3D;
import openfl.display3D._internal.Context3DState;
import openfl.display3D.textures.TextureBase;
import openfl.events.Event;
import openfl.events.RenderEvent;
import openfl.geom.ColorTransform;
import openfl.geom.Matrix;
import openfl.geom.Rectangle;
import openfl.text.TextField;
import starling.animation.Tween;
import starling.core.Starling;
import starling.display.DisplayObject as StarlingDisplayObject;
import starling.display.DisplayObjectContainer as StarlingContainer;
import starling.display.Quad;
import starling.display.Sprite as StarlingSprite;
import starling.events.Event as StarlingEvent;
import starling.filters.ColorMatrixFilter;
import starling.filters.FragmentFilter;
import starling.rendering.BatchProcessor;
import starling.rendering.Painter;

private class WorldContainerSprite extends StarlingSprite {
	public function new() {
		super();
		name = "display_tweaks_world";
		touchable = false;
	}

	override public function getBounds(targetSpace:StarlingDisplayObject, out:Rectangle = null):Rectangle {
		if (stage != null && targetSpace == stage) {
			return stage.getStageBounds(targetSpace, out);
		}
		return super.getBounds(targetSpace, out);
	}
}

class DisplayScaleManager {
	static inline final DESIGN_W:Float = 1920.0;
	static inline final DESIGN_H:Float = 1080.0;

	var facade:DBFacade;
	var stage:Stage;
	var settings:SettingsManager;
	var logFn:String->Void;
	var hudAnchor:HudAnchorManager = new HudAnchorManager();

	var cachedStarling:Starling;
	var cachedStage3D:Stage3D;
	var cachedWorld:StarlingDisplayObject;
	var cachedLetterbox:DisplayObject;

	// NativeOverlay isolation: Starling.onEnterFrame overwrites _nativeOverlay (which DRH swaps onto scalingRoot).
	// Rebinding _nativeOverlay to an empty dummy Sprite prevents priority-0 corruption before DBFacade.mainLoop.
	var dummyOverlay:Sprite;
	var detachedStarling:Starling;
	var overlayDetached:Bool = false;

	// Cached screen-space Starling layers when StarlingWorld is absent and st.root carries layers directly.
	var screenSpaceLayers:Array<StarlingDisplayObject> = [];
	var tempMoveLayers:Array<StarlingDisplayObject> = [];
	var cachedStarRootCount:Int = -1;

	// World-only Render Scale & Upscaler container + filter (keeps StarlingHud and Flash UI crisp at native resolution).
	var customWorld:WorldContainerSprite;
	var worldFilter:WorldUpscaleFilter;
	var activeDeathColorMatrix:Null<Array<Float>> = null;
	var renderListenerStarling:Starling;

	// Guards OpenFL Context3D.__contextState.renderToTexture against child FilterHelper allocations while worldRTT is active.
	static var sCachedCtx3D:Context3D;
	static var sCachedCtxState:Context3DState;
	static var sCachedState:Context3DState;
	static var sCachedRttBase:TextureBase;
	static var sCachedRttFbo:Dynamic;
	var hookedPainter:Painter;
	var painterBatchHooks:Array<{ field:String, bp:BatchProcessor, orig:Dynamic, wrapped:Dynamic }> = [];

	// Opaque black stage framing overlay masking out-of-bounds artwork around boxRect (or 16:9 viewport in Standard).
	var letterboxOverlay:Shape;
	var lastLbStageW:Int = -1;
	var lastLbStageH:Int = -1;
	var lastLbX:Int = -1;
	var lastLbY:Int = -1;
	var lastLbW:Int = -1;
	var lastLbH:Int = -1;

	// Offscreen GPU FBO resolution scaling for Flash scalingRoot in Fullscreen/Borderless.
	var flashResActive:Bool = false;
	var flashResPre:Sprite;
	var flashResBitmap:Bitmap;
	var flashResTarget:BitmapData;
	var flashResRenderer:OpenGLRenderer;
	var flashResW:Int = 0;
	var flashResH:Int = 0;
	var targetLbX:Int = 0;
	var targetLbY:Int = 0;
	var targetLbW:Int = 1920;
	var targetLbH:Int = 1080;
	var flashResHiddenRoot:Bool = false;

	// Side artwork (left.jpg / right.jpg from DBFacade.loadBackground) cached from scalingRoot.
	var sideArtObjects:Array<DisplayObject> = [];
	var cachedFlashRootCount:Int = -1;

	// SceneGraphComponent.mFadeSprite (layer 100) and LetterboxEffect.mRectSprite (layer 100) Extended View state.
	var cachedSceneGraphCls:Dynamic = null;
	var sceneGraphClsResolved:Bool = false;
	var lastFadeSprite:Dynamic = null;
	var lastFadeX:Float = 0.0;
	var lastFadeY:Float = 0.0;
	var lastFadeW:Float = -1.0;
	var lastFadeH:Float = -1.0;
	var lastCutsceneEff:Dynamic = null;
	var lastCutsceneLb:Dynamic = null;
	var lastCutsceneLbW:Int = -1;
	var lastCutsceneLbH:Int = -1;

	// Preallocated FloatVector (20 floats: x,y,z,u,v * 4) created via Type.resolveClass for cppia compatibility.
	var quadVerts:Dynamic;

	// Target transform values applied cleanly when Adaptive/Stretch framing differs from native 16:9.
	var targetRootX:Float = 0;
	var targetRootY:Float = 0;
	var targetRootScaleX:Float = 1;
	var targetRootScaleY:Float = 1;
	var targetWorldOffX:Float = 0;
	var targetWorldOffY:Float = 0;
	var currentStarW:Int = 1920;
	var currentStarH:Int = 1080;
	var currentNeedExpand:Bool = false;
	var currentViewOption:String = "standard";
	var currentKeepSideArt:Bool = true;
	var currentDungeonFovPct:Float = 100.0;
	var currentHudScale:Float = 1.0;
	var currentHudSpreadRatio:Float = 0.0;
	var mobileManagedLayout:Bool = false;
	var safeInsetLeft:Float = 0.0;
	var safeInsetTop:Float = 0.0;
	var safeInsetRight:Float = 0.0;
	var safeInsetBottom:Float = 0.0;

	// Non-destructive Dungeon FOV zoom tracking (active strictly in RunState).
	var fovActive:Bool = false;
	var fovTrackedCam:Null<Camera> = null;
	var fovBaseDefaultZoom:Float = 1.0;
	var fovAppliedDefaultZoom:Float = Math.NaN;
	var fovLastObservedZoom:Float = Math.NaN;
	var fovLastWrittenScale:Float = 1.0;
	var fovScaledTween:Null<TweenHandle> = null;
	var fovTweenVanillaEnd:Float = 1.0;
	var currentRenderScale:Float = 1.0;
	var currentUpscalerMode:String = "off";
	var currentFilterSharpness:Float = 80.0;
	var currentResFactorX:Float = 1.0;
	var currentResFactorY:Float = 1.0;
	var currentDisplayMode:String = "default";
	var cachedWorldFilterRes:Float = 1.0;
	var cachedNeedWatch:Bool = false;
	var targetVpX:Int = 0;
	var targetVpY:Int = 0;
	var targetVpW:Int = 1920;
	var targetVpH:Int = 1080;
	var textNormalizeScheduled:Bool = false;
	var textAddedHooked:Bool = false;
	var hookedScalingRoot:DisplayObjectContainer = null;
	var pendingTextNodes:Array<DisplayObject> = [];
	var pendingFullTextNormalize:Bool = false;

	// Adaptive fallback hooks (active only if _nativeOverlay isolation wasn't applied) + RunState sync.
	var adaptiveFallbackActive:Bool = false;
	var stateWatchTask:Task;
	var tileExpandTask:Task;
	var lastInRunState:Int = -1; // -1 uninitialized, 0 Town/Menu, 1 RunState
	var extraVisibleTiles:Array<Tile> = [];
	var nextExtraTiles:Array<Tile> = [];
	var nonNullTiles:Array<Tile> = [];
	var attemptedFillerCells:Map<Int, Bool> = new Map();
	var outerFillerTiles:Map<Int, Tile> = new Map();
	var outerFillerList:Array<Tile> = [];
	var cachedFillerId:Null<String> = null;
	var cachedFillerIdFloor:Dynamic = null;
	var currentNeedTileExpand:Bool = false;
	var cachedFloor:Dynamic;
	var cachedTileGrid:TileGrid;
	var cachedTilesVec:Dynamic;
	var cachedRawTileCount:Int = -1;
	var lastTileVrX:Float = Math.NaN;
	var lastTileVrY:Float = 0.0;
	var lastTileVrW:Float = 0.0;
	var lastTileVrH:Float = 0.0;
	var lastTileZoom:Float = Math.NaN;
	var lastTileStageW:Int = -1;
	var lastTileStageH:Int = -1;

	var suppressResizeEvent:Bool = false;
	var customQuadActive:Bool = false;
	var lastQuadW:Int = -1;
	var lastQuadH:Int = -1;
	var pendingBackBufferRefresh:Int = 0;
	var contextListenerAttached:Bool = false;
	var orientationListenerAttached:Bool = false;

	public function new(facade:DBFacade, settings:SettingsManager, logFn:String->Void) {
		this.facade = facade;
		this.stage = facade.stageRef;
		this.settings = settings;
		this.logFn = logFn;

		var fvCls = Type.resolveClass("openfl._Vector.FloatVector");
		if (fvCls != null) {
			quadVerts = Type.createInstance(fvCls, [
				0,
				true,
				[
					0.0, 0.0, 0.0, 1.0, 1.0,
					0.0, 0.0, 0.0, 0.0, 1.0,
					0.0, 0.0, 0.0, 1.0, 0.0,
					0.0, 0.0, 0.0, 0.0, 0.0
				],
				false
			]);
		}

		// Negative priority runs strictly AFTER Facade.updateScaling (0) and SceneGraphManager.onResize (0)
		stage.addEventListener(Event.RESIZE, onStageResize, false, -100);
		if (settings != null && settings.isMobile && Application.current != null) {
			Application.current.onDisplayOrientationChange.add(onMobileOrientationChange);
			orientationListenerAttached = true;
		}
	}

	function onMobileOrientationChange(_:Int, _:Orientation):Void {
		if (!suppressResizeEvent) {
			apply();
		}
	}

	public inline function setResizeSuppressed(suppressed:Bool):Void {
		suppressResizeEvent = suppressed;
	}

	function onStageResize(_:Event):Void {
		if (suppressResizeEvent) {
			return;
		}
		apply();
	}

	function onContextCreated(_:Event):Void {
		customQuadActive = false;
		lastQuadW = -1;
		lastQuadH = -1;
		disposeFlashResTarget();
		apply();
	}

	public function apply():Void {
		if (stage == null || stage.window == null || facade == null) {
			return;
		}

		var stageW = stage.stageWidth;
		var stageH = stage.stageHeight;
		if (stageW < 1 || stageH < 1) {
			return;
		}

		var isMobile = settings.isMobile;
		var displayMode = settings.getDisplayMode();
		var targetAspect = settings.getAspectRatioFloat();
		var resW = settings.getResolutionWidth();
		var resH = settings.getResolutionHeight();
		var viewOption = settings.getViewOption();
		var renderScale = settings.getEffectiveRenderScale();
		currentViewOption = viewOption;
		currentKeepSideArt = settings.getKeepSideArt();
		currentDungeonFovPct = settings.getDungeonFov();
		currentHudScale = settings.getHudScale();
		currentHudSpreadRatio = settings.getHudUltrawideSpread();
		currentRenderScale = renderScale;
		currentUpscalerMode = settings.getUpscalerMode();
		currentFilterSharpness = settings.getFilterSharpness();
		currentDisplayMode = displayMode;

		// Cooperate with mobile builds that already manage dynamic viewWidth/viewHeight.
		mobileManagedLayout = isMobile && (Math.abs(facade.viewWidth - DESIGN_W) > 1.0 || Math.abs(facade.viewHeight - DESIGN_H) > 1.0);
		if (mobileManagedLayout) {
			currentNeedExpand = false;
			targetWorldOffX = 0.0;
			targetWorldOffY = 0.0;
			currentResFactorX = 1.0;
			currentResFactorY = 1.0;
			currentStarW = Std.int(Math.max(1.0, Math.round(facade.viewWidth)));
			currentStarH = Std.int(Math.max(1.0, Math.round(facade.viewHeight)));
			cachedNeedWatch = true;
			lastTileVrX = Math.NaN;
			targetVpX = 0;
			targetVpY = 0;
			targetVpW = stageW;
			targetVpH = stageH;
			var mobSt = getStarling();
			if (mobSt != null) {
				cachedStarling = mobSt;
				if (mobSt.stage != null) {
					currentStarW = mobSt.stage.stageWidth;
					currentStarH = mobSt.stage.stageHeight;
				}
				if (mobSt.viewPort != null) {
					targetVpX = Std.int(mobSt.viewPort.x);
					targetVpY = Std.int(mobSt.viewPort.y);
					targetVpW = Std.int(Math.max(1.0, mobSt.viewPort.width));
					targetVpH = Std.int(Math.max(1.0, mobSt.viewPort.height));
				}
				cachedWorldFilterRes = computeWorldFilterResolution();
				syncStarlingWorldOffset(mobSt);
				syncStarlingRenderListener(mobSt);
			}
			var mobScaleX = currentStarW > 0 ? (targetVpW / currentStarW) : 1.0;
			var mobScaleY = currentStarH > 0 ? (targetVpH / currentStarH) : 1.0;
			computeMobileSafeInsets(stageW, stageH, targetVpX, targetVpY, targetVpW, targetVpH, mobScaleX, mobScaleY);
			syncRunStateVisuals(true);
			updateStateWatch(cachedNeedWatch);
			return;
		}

		var isFullCanvas = !isMobile && (displayMode == "fullscreen" || displayMode == "borderless");
		if (isMobile) {
			targetAspect = stageW / stageH;
		}

		// 1. Determine the outer active canvas box inside stageW x stageH.
		// In Fullscreen/Borderless + Stretch, fill the full monitor surface edge-to-edge (zero black bars)
		// and stretch the targetAspect canvas inside it.
		var boxX:Int = 0;
		var boxY:Int = 0;
		var boxW:Int = stageW;
		var boxH:Int = stageH;

		if (isFullCanvas && viewOption != "stretch" && targetAspect > 0) {
			var stageAspect = stageW / stageH;
			if (Math.abs(stageAspect - targetAspect) > 0.002) {
				if (stageAspect > targetAspect) {
					boxH = stageH;
					boxW = Math.round(stageH * targetAspect);
					if (boxW > stageW) boxW = stageW;
					if (boxW < 1) boxW = 1;
					boxX = Math.round((stageW - boxW) * 0.5);
					boxY = 0;
				} else {
					boxW = stageW;
					boxH = Math.round(stageW / targetAspect);
					if (boxH > stageH) boxH = stageH;
					if (boxH < 1) boxH = 1;
					boxX = 0;
					boxY = Math.round((stageH - boxH) * 0.5);
				}
			}
		}

		// 2. Apply View Option (Standard / Adaptive / Stretch) within the canvas box.
		var vpX:Int = boxX;
		var vpY:Int = boxY;
		var vpW:Int = boxW;
		var vpH:Int = boxH;
		var starW:Int = 1920;
		var starH:Int = 1080;
		var worldOffX:Float = 0.0;
		var worldOffY:Float = 0.0;
		var rootX:Float = boxX;
		var rootY:Float = boxY;
		var rootScaleX:Float = 1.0;
		var rootScaleY:Float = 1.0;
		var needExpand:Bool = false;

		if (viewOption == "adaptive") {
			vpX = boxX;
			vpY = boxY;
			vpW = boxW;
			vpH = boxH;
			var fitScale = Math.min(vpW / DESIGN_W, vpH / DESIGN_H);
			if (fitScale <= 0) fitScale = 1.0;
			starW = Math.round(vpW / fitScale);
			starH = Math.round(vpH / fitScale);
			if (starW < 1) starW = 1;
			if (starH < 1) starH = 1;

			worldOffX = (starW - DESIGN_W) * 0.5;
			worldOffY = (starH - DESIGN_H) * 0.5;

			rootScaleX = vpW / starW;
			rootScaleY = vpH / starH;
			rootX = vpX + worldOffX * rootScaleX;
			rootY = vpY + worldOffY * rootScaleY;

			needExpand = Math.abs(worldOffX) >= 0.5 || Math.abs(worldOffY) >= 0.5;
		} else if (viewOption == "stretch") {
			vpX = boxX;
			vpY = boxY;
			vpW = boxW;
			vpH = boxH;
			if (isFullCanvas && targetAspect > 0) {
				var designAspect = DESIGN_W / DESIGN_H;
				if (Math.abs(targetAspect - designAspect) > 0.002) {
					if (targetAspect > designAspect) {
						starH = 1080;
						starW = Math.round(DESIGN_H * targetAspect);
					} else {
						starW = 1920;
						starH = Math.round(DESIGN_W / targetAspect);
					}
				}
			}
			if (starW < 1) starW = 1;
			if (starH < 1) starH = 1;

			worldOffX = (starW - DESIGN_W) * 0.5;
			worldOffY = (starH - DESIGN_H) * 0.5;

			rootScaleX = vpW / starW;
			rootScaleY = vpH / starH;
			rootX = vpX + worldOffX * rootScaleX;
			rootY = vpY + worldOffY * rootScaleY;

			needExpand = Math.abs(worldOffX) >= 0.5 || Math.abs(worldOffY) >= 0.5;
		} else {
			var fitScale = Math.min(boxW / DESIGN_W, boxH / DESIGN_H);
			if (fitScale <= 0) fitScale = 1.0;
			vpW = Math.round(DESIGN_W * fitScale);
			vpH = Math.round(DESIGN_H * fitScale);
			if (vpW > boxW) vpW = boxW;
			if (vpH > boxH) vpH = boxH;
			if (vpW < 1) vpW = 1;
			if (vpH < 1) vpH = 1;
			vpX = boxX + Math.round((boxW - vpW) * 0.5);
			vpY = boxY + Math.round((boxH - vpH) * 0.5);
			starW = 1920;
			starH = 1080;
			rootX = vpX;
			rootY = vpY;
			rootScaleX = vpW / DESIGN_W;
			rootScaleY = vpH / DESIGN_H;
		}

		var dpr = stage.window != null && stage.window.scale > 0 ? stage.window.scale : 1.0;
		targetRootX = rootX;
		targetRootY = rootY;
		targetRootScaleX = rootScaleX;
		targetRootScaleY = rootScaleY;
		targetWorldOffX = worldOffX;
		targetWorldOffY = worldOffY;
		currentStarW = starW;
		currentStarH = starH;
		currentNeedExpand = needExpand;
		currentResFactorX = (isFullCanvas && boxW > 0) ? (resW / (boxW * dpr)) : 1.0;
		currentResFactorY = (isFullCanvas && boxH > 0) ? (resH / (boxH * dpr)) : 1.0;
		// Watch Town <-> RunState transitions in all display modes so black stage color and death-filter sync always activate cleanly.
		cachedNeedWatch = true;
		lastTileVrX = Math.NaN;
		targetVpX = vpX;
		targetVpY = vpY;
		targetVpW = vpW;
		targetVpH = vpH;
		computeMobileSafeInsets(stageW, stageH, vpX, vpY, vpW, vpH, rootScaleX, rootScaleY);
		cachedWorldFilterRes = computeWorldFilterResolution();

		// 3. Apply Flash scalingRoot transform, facade.mViewScale, & full-screen modal curtain.
		var root = facade.scalingRoot;
		if (root != null) {
			if (root.x != rootX) root.x = rootX;
			if (root.y != rootY) root.y = rootY;
			if (root.scaleX != rootScaleX) root.scaleX = rootScaleX;
			if (root.scaleY != rootScaleY) root.scaleY = rootScaleY;
		}
		@:privateAccess facade.mViewScale = Math.min(rootScaleX, rootScaleY);
		syncPopupCurtain(starW, starH);
		var rootScaled = Math.abs(rootScaleX - 1.0) > 0.001 || Math.abs(rootScaleY - 1.0) > 0.001;
		ensureTextOffsetHook(rootScaled);
		if (rootScaled) {
			scheduleTextNormalize(true);
		}
		syncFadeSprite(starW, starH);
		syncCutsceneLetterbox(starW, starH);

		// Mask everything outside the active canvas (prevents off-stage UI / left.jpg bleed and eliminates white alpha=0 bars).
		var lbX = boxX;
		var lbY = boxY;
		var lbW = boxW;
		var lbH = boxH;
		if (viewOption == "standard") {
			if (currentKeepSideArt) {
				if (vpH >= stageH - 1 && stageW > vpW + 1) {
					lbX = 0;
					lbY = 0;
					lbW = stageW;
					lbH = stageH;
				}
			} else {
				lbX = vpX;
				lbY = vpY;
				lbW = vpW;
				lbH = vpH;
			}
		}
		updateStageLetterbox(stageW, stageH, lbX, lbY, lbW, lbH);
		syncFlashResScaling(isFullCanvas, dpr, lbX, lbY, lbW, lbH);

		// 4. Sync Starling stage, isolate _nativeOverlay, apply Stage3D backbuffer, and configure world-only Render Scale.
		var st = getStarling();
		if (st != null) {
			cachedStarling = st;
			ensureOverlayIsolation(st, root);
			setAdaptiveFallbackHooks(needExpand && !overlayDetached);

			if (st.stage != null) {
				if (st.stage.stageWidth != starW) {
					st.stage.stageWidth = starW;
				}
				if (st.stage.stageHeight != starH) {
					st.stage.stageHeight = starH;
				}
			}

			var curVp = st.viewPort;
			var vpChanged = curVp == null || Std.int(curVp.x) != vpX || Std.int(curVp.y) != vpY
				|| Std.int(curVp.width) != vpW || Std.int(curVp.height) != vpH;
			if (vpChanged) {
				st.viewPort = new Rectangle(vpX, vpY, vpW, vpH);
				pendingBackBufferRefresh = 2;
				// Commit Starling's viewport immediately so next frame's updateViewPort()
				// does not overwrite custom Stage3D resolution backbuffer sizing.
				try {
					@:privateAccess st.updateViewPort(true);
				} catch (e:Dynamic) {
					if (logFn != null) {
						logFn("updateViewPort skipped: " + Std.string(e));
					}
				}
			}

			syncStage3D(st, vpX, vpY, vpW, vpH, currentResFactorX, currentResFactorY);
			cachedWorldFilterRes = computeWorldFilterResolution();
			syncStarlingWorldOffset(st);
			syncFadeWash();
			syncStarlingRenderListener(st);
		} else {
			setAdaptiveFallbackHooks(needExpand);
		}

		syncRunStateVisuals(true);
		updateStateWatch(cachedNeedWatch);
	}

	inline function hasSafeInsets():Bool {
		return safeInsetLeft > 0.01 || safeInsetTop > 0.01 || safeInsetRight > 0.01 || safeInsetBottom > 0.01;
	}

	function computeMobileSafeInsets(stageW:Int, stageH:Int, vpX:Int, vpY:Int, vpW:Int, vpH:Int, scaleX:Float, scaleY:Float):Void {
		safeInsetLeft = 0.0;
		safeInsetTop = 0.0;
		safeInsetRight = 0.0;
		safeInsetBottom = 0.0;
		if (settings == null || !settings.isMobile || stage == null || stage.window == null || stageW < 1 || stageH < 1) {
			return;
		}
		var disp = stage.window.display;
		if (disp == null) {
			return;
		}
		try {
			var bounds = disp.bounds;
			var safe = disp.safeArea;
			if (bounds == null || safe == null || bounds.width <= 0 || bounds.height <= 0 || safe.width <= 0 || safe.height <= 0) {
				return;
			}
			var fracL = Math.max(0.0, Math.min(0.25, (safe.x - bounds.x) / bounds.width));
			var fracT = Math.max(0.0, Math.min(0.25, (safe.y - bounds.y) / bounds.height));
			var fracR = Math.max(0.0, Math.min(0.25, ((bounds.x + bounds.width) - (safe.x + safe.width)) / bounds.width));
			var fracB = Math.max(0.0, Math.min(0.25, ((bounds.y + bounds.height) - (safe.y + safe.height)) / bounds.height));

			var insetStageL = Math.max(0.0, fracL * stageW - vpX);
			var insetStageT = Math.max(0.0, fracT * stageH - vpY);
			var insetStageR = Math.max(0.0, fracR * stageW - Math.max(0, stageW - (vpX + vpW)));
			var insetStageB = Math.max(0.0, fracB * stageH - Math.max(0, stageH - (vpY + vpH)));

			var sx = scaleX > 0.001 ? scaleX : 1.0;
			var sy = scaleY > 0.001 ? scaleY : 1.0;
			safeInsetLeft = insetStageL / sx;
			safeInsetTop = insetStageT / sy;
			safeInsetRight = insetStageR / sx;
			safeInsetBottom = insetStageB / sy;
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("safeArea read skipped: " + Std.string(e));
			}
		}
	}

	static inline function getZoomTween(handle:Null<TweenHandle>):Null<Tween> {
		if (handle == null || handle.isKilled || handle.isComplete) {
			return null;
		}
		var primary:Dynamic = @:privateAccess handle.mPrimary;
		return Std.downcast(primary, Tween);
	}

	static function findZoomPropIndex(tween:Tween):Int {
		var props:Vector<String> = @:privateAccess tween._properties;
		if (props == null) {
			return -1;
		}
		for (i in 0...props.length) {
			if (props[i] == "zoom") {
				return i;
			}
		}
		return -1;
	}

	function syncDungeonFov(inRun:Bool):Void {
		var wantFov = inRun && Math.abs(currentDungeonFovPct - 100.0) > 0.1;
		var cam:Null<Camera> = (facade != null) ? facade.camera : null;
		if (!wantFov || cam == null) {
			if (fovActive) {
				restoreDungeonFov();
			}
			return;
		}

		if (fovTrackedCam != cam) {
			if (fovActive && fovTrackedCam != null) {
				restoreDungeonFov();
			}
			fovTrackedCam = cam;
			fovAppliedDefaultZoom = Math.NaN;
			fovLastObservedZoom = Math.NaN;
			fovLastWrittenScale = 1.0;
			fovScaledTween = null;
			var rawDef:Float = @:privateAccess cam.mDefaultZoom;
			fovBaseDefaultZoom = (!Math.isNaN(rawDef) && rawDef > 0.0) ? rawDef : 1.0;
		}

		var fovScale = 100.0 / currentDungeonFovPct;
		var minZ:Float = @:privateAccess cam.mMinZoom;
		var maxZ:Float = @:privateAccess cam.mMaxZoom;
		if (minZ <= 0.0) minZ = 0.01;
		if (maxZ < minZ) maxZ = 10.0;

		var curDef:Float = @:privateAccess cam.mDefaultZoom;
		if (Math.isNaN(fovAppliedDefaultZoom) || Math.isNaN(curDef) || Math.abs(curDef - fovAppliedDefaultZoom) > 0.0005) {
			fovBaseDefaultZoom = (!Math.isNaN(curDef) && curDef > 0.0) ? curDef : 1.0;
		}
		var targetDefault = Math.min(maxZ, Math.max(minZ, fovBaseDefaultZoom * fovScale));

		var prevScale = fovLastWrittenScale > 0.0 ? fovLastWrittenScale : 1.0;
		var scaleRatio = fovScale / prevScale;
		var scaleChanged = Math.abs(scaleRatio - 1.0) > 0.0005;

		var curZoom:Float = @:privateAccess cam.mZoom;
		var tweenHandle:Null<TweenHandle> = @:privateAccess cam.mTweenZoom;
		var activeTween:Null<Tween> = getZoomTween(tweenHandle);
		var dirty = false;

		if (!fovActive || Math.isNaN(curDef) || Math.abs(curDef - targetDefault) > 0.0005) {
			@:privateAccess cam.mDefaultZoom = targetDefault;
			fovAppliedDefaultZoom = targetDefault;
		}

		if (activeTween != null) {
			var zIdx = findZoomPropIndex(activeTween);
			if (zIdx >= 0) {
				var starts:Vector<Float> = @:privateAccess activeTween._startValues;
				var ends:Vector<Float> = @:privateAccess activeTween._endValues;
				if (starts != null && ends != null && zIdx < starts.length && zIdx < ends.length) {
					if (fovScaledTween != tweenHandle) {
						fovScaledTween = tweenHandle;
						var rawEnd = ends[zIdx];
						if (Math.abs(rawEnd - targetDefault) <= 0.0005) {
							fovTweenVanillaEnd = fovBaseDefaultZoom;
						} else {
							fovTweenVanillaEnd = rawEnd;
							ends[zIdx] = Math.min(maxZ, Math.max(minZ, rawEnd * fovScale));
						}
						if (!fovActive || (!Math.isNaN(fovLastObservedZoom) && Math.abs(starts[zIdx] - fovLastObservedZoom) > 0.0005)) {
							if (Math.abs(starts[zIdx] - fovBaseDefaultZoom) <= 0.0005) {
								starts[zIdx] = targetDefault;
							}
						}
						var nextStartZoom = Math.min(maxZ, Math.max(minZ, curZoom * scaleRatio));
						if (!fovActive && Math.abs(curZoom - fovBaseDefaultZoom) <= 0.0005) {
							nextStartZoom = targetDefault;
						}
						if (Math.abs(nextStartZoom - curZoom) > 0.0005) {
							@:privateAccess cam.mZoom = nextStartZoom;
							dirty = true;
							curZoom = nextStartZoom;
						}
					} else if (scaleChanged) {
						if (!Math.isNaN(starts[zIdx])) {
							starts[zIdx] = Math.min(maxZ, Math.max(minZ, starts[zIdx] * scaleRatio));
						}
						ends[zIdx] = Math.min(maxZ, Math.max(minZ, fovTweenVanillaEnd * fovScale));
						var nextZ = Math.min(maxZ, Math.max(minZ, curZoom * scaleRatio));
						@:privateAccess cam.mZoom = nextZ;
						dirty = true;
						curZoom = nextZ;
					}
				}
			}
		} else {
			fovScaledTween = null;
			var gameChangedZoom = !fovActive || Math.isNaN(fovLastObservedZoom) || Math.abs(curZoom - fovLastObservedZoom) > 0.0005;
			if (gameChangedZoom) {
				if (Math.abs(curZoom - targetDefault) > 0.0005) {
					var scaled = Math.min(maxZ, Math.max(minZ, curZoom * fovScale));
					if (Math.abs(scaled - curZoom) > 0.0005) {
						@:privateAccess cam.mZoom = scaled;
						dirty = true;
						curZoom = scaled;
					}
				}
			} else if (scaleChanged) {
				var rescaled = Math.min(maxZ, Math.max(minZ, curZoom * scaleRatio));
				if (Math.abs(rescaled - curZoom) > 0.0005) {
					@:privateAccess cam.mZoom = rescaled;
					dirty = true;
					curZoom = rescaled;
				}
			}
		}

		if (dirty) {
			@:privateAccess cam.mTransformDirty = true;
			try {
				cam.update(null);
			} catch (_:Dynamic) {}
		}
		fovActive = true;
		fovLastObservedZoom = @:privateAccess cam.mZoom;
		fovLastWrittenScale = fovScale;
	}

	function restoreDungeonFov():Void {
		var cam = fovTrackedCam != null ? fovTrackedCam : (facade != null ? facade.camera : null);
		if (cam != null && fovActive) {
			var prevScale = fovLastWrittenScale > 0.0 ? fovLastWrittenScale : 1.0;
			var minZ:Float = @:privateAccess cam.mMinZoom;
			var maxZ:Float = @:privateAccess cam.mMaxZoom;
			if (minZ <= 0.0) minZ = 0.01;
			if (maxZ < minZ) maxZ = 10.0;

			@:privateAccess cam.mDefaultZoom = fovBaseDefaultZoom;
			var curZoom:Float = @:privateAccess cam.mZoom;
			@:privateAccess cam.mZoom = Math.min(maxZ, Math.max(minZ, curZoom / prevScale));

			var tweenHandle:Null<TweenHandle> = @:privateAccess cam.mTweenZoom;
			var activeTween:Null<Tween> = getZoomTween(tweenHandle);
			if (activeTween != null && tweenHandle == fovScaledTween) {
				var zIdx = findZoomPropIndex(activeTween);
				if (zIdx >= 0) {
					var starts:Vector<Float> = @:privateAccess activeTween._startValues;
					var ends:Vector<Float> = @:privateAccess activeTween._endValues;
					if (starts != null && zIdx < starts.length && !Math.isNaN(starts[zIdx])) {
						starts[zIdx] = Math.min(maxZ, Math.max(minZ, starts[zIdx] / prevScale));
					}
					if (ends != null && zIdx < ends.length) {
						ends[zIdx] = Math.min(maxZ, Math.max(minZ, fovTweenVanillaEnd));
					}
				}
			}
			@:privateAccess cam.mTransformDirty = true;
			try {
				cam.update(null);
			} catch (_:Dynamic) {}
		}
		fovActive = false;
		fovTrackedCam = null;
		fovBaseDefaultZoom = 1.0;
		fovAppliedDefaultZoom = Math.NaN;
		fovLastObservedZoom = Math.NaN;
		fovLastWrittenScale = 1.0;
		fovScaledTween = null;
		fovTweenVanillaEnd = 1.0;
	}

	function syncPopupCurtain(starW:Int, starH:Int):Void {
		if (facade == null || facade.sceneGraphManager == null) {
			return;
		}
		var curtain:Sprite = @:privateAccess facade.sceneGraphManager.mPopupCurtain;
		if (curtain == null) {
			return;
		}
		var rx = currentNeedExpand ? -targetWorldOffX : 0.0;
		var ry = currentNeedExpand ? -targetWorldOffY : 0.0;
		var rw = currentNeedExpand ? starW * 1.0 : DESIGN_W;
		var rh = currentNeedExpand ? starH * 1.0 : DESIGN_H;
		curtain.graphics.clear();
		curtain.graphics.beginFill(0x000000);
		curtain.graphics.drawRect(rx, ry, rw, rh);
		curtain.graphics.endFill();
	}

	function syncFadeWash():Void {
		if (facade == null || facade.starlingLayerManager == null) {
			return;
		}
		var wash:Quad = @:privateAccess facade.starlingLayerManager.mFadeWash;
		if (wash == null) {
			return;
		}
		// StarlingLayer 34 (inScreenSpace = true) sits at Starling stage origin (0, 0), not inside mWorld.
		var tw = currentNeedExpand ? currentStarW * 1.0 : DESIGN_W;
		var th = currentNeedExpand ? currentStarH * 1.0 : DESIGN_H;
		if (wash.x != 0.0) wash.x = 0.0;
		if (wash.y != 0.0) wash.y = 0.0;
		if (wash.width != tw) wash.width = tw;
		if (wash.height != th) wash.height = th;
	}

	function syncTweenLayerOffset():Void {
		if (facade == null || facade.starlingLayerManager == null) {
			return;
		}
		var tweenLayer = facade.starlingLayerManager.getLayer(50);
		if (tweenLayer == null) {
			return;
		}
		// DooberView.collectedEffect places start (designLocalToGlobal) and end (hud.*Destination)
		// in scalingRoot / StarlingHudRoot design space, which sits at (targetWorldOffX, targetWorldOffY)
		// on Starling stage. When st.root itself is shifted (legacy branch), Layer 50 inherits it and stays at (0, 0).
		var st = getStarling();
		var rootShifted = (st != null && st.root != null && (Math.abs(st.root.x) > 0.01 || Math.abs(st.root.y) > 0.01));
		var tx = rootShifted ? 0.0 : targetWorldOffX;
		var ty = rootShifted ? 0.0 : targetWorldOffY;
		if (tweenLayer.x != tx) tweenLayer.x = tx;
		if (tweenLayer.y != ty) tweenLayer.y = ty;
	}

	function syncFadeSprite(starW:Int, starH:Int):Void {
		if (!sceneGraphClsResolved) {
			sceneGraphClsResolved = true;
			cachedSceneGraphCls = Type.resolveClass("brain.sceneGraph.SceneGraphComponent");
		}
		var cls = cachedSceneGraphCls;
		if (cls == null) {
			return;
		}
		var fadeObj:DisplayObject = Std.downcast(Reflect.field(cls, "mFadeSprite"), DisplayObject);
		if (fadeObj == null) {
			lastFadeSprite = null;
			return;
		}
		var expand = currentNeedExpand && (starW > 1920 || starH > 1080);
		var tx = expand ? -(starW - 1920) * 0.5 : 0.0;
		var ty = expand ? -(starH - 1080) * 0.5 : 0.0;
		var tw = expand ? starW * 1.0 : DESIGN_W;
		var th = expand ? starH * 1.0 : DESIGN_H;
		if (fadeObj == lastFadeSprite
			&& Math.abs(fadeObj.x - tx) <= 0.5
			&& Math.abs(fadeObj.y - ty) <= 0.5
			&& (fadeObj.width <= 1.0 || Math.abs(fadeObj.width - tw) <= 1.0)
			&& (fadeObj.height <= 1.0 || Math.abs(fadeObj.height - th) <= 1.0)
			&& lastFadeX == tx && lastFadeY == ty && lastFadeW == tw && lastFadeH == th) {
			return;
		}
		fadeObj.x = tx;
		fadeObj.y = ty;
		if (fadeObj.width > 1.0 && fadeObj.height > 1.0) {
			fadeObj.width = tw;
			fadeObj.height = th;
		} else {
			fadeObj.scaleX = tw / DESIGN_W;
			fadeObj.scaleY = th / DESIGN_H;
		}
		lastFadeSprite = fadeObj;
		lastFadeX = tx;
		lastFadeY = ty;
		lastFadeW = tw;
		lastFadeH = th;
	}

	function syncCutsceneLetterbox(starW:Int, starH:Int):Void {
		if (facade == null || facade.camera == null) {
			return;
		}
		var eff:Dynamic = @:privateAccess facade.camera.mLetterboxEffect;
		if (eff == null) {
			lastCutsceneEff = null;
			lastCutsceneLb = null;
			return;
		}
		var lbObj:DisplayObject = null;
		if (eff == lastCutsceneEff && lastCutsceneLb != null) {
			lbObj = lastCutsceneLb;
		} else {
			lbObj = Std.downcast(Reflect.field(eff, "mRectSprite"), DisplayObject);
			lastCutsceneEff = eff;
		}
		if (lbObj == null) {
			lastCutsceneLb = null;
			return;
		}
		var expand = currentNeedExpand && (starW > 1920 || starH > 1080);
		var targetW = expand ? starW : 1920;
		var targetH = expand ? starH : 1080;
		var tx = expand ? -(starW - 1920) * 0.5 : 0.0;
		var ty = expand ? -(starH - 1080) * 0.5 : 0.0;
		var sx = targetW / DESIGN_W;
		var sy = targetH / DESIGN_H;
		if (lbObj == lastCutsceneLb
			&& lastCutsceneLbW == targetW
			&& lastCutsceneLbH == targetH
			&& Math.abs(lbObj.x - tx) <= 0.5
			&& Math.abs(lbObj.y - ty) <= 0.5
			&& Math.abs(lbObj.scaleX - sx) <= 0.001
			&& Math.abs(lbObj.scaleY - sy) <= 0.001) {
			return;
		}
		lbObj.x = tx;
		lbObj.y = ty;
		lbObj.scaleX = sx;
		lbObj.scaleY = sy;
		lastCutsceneLb = lbObj;
		lastCutsceneLbW = targetW;
		lastCutsceneLbH = targetH;
	}

	function uploadStage3DQuad(stage3D:Stage3D, quadW:Int, quadH:Int):Bool {
		if (stage3D == null || quadVerts == null) {
			return false;
		}
		var vb:VertexBuffer3D = cast Reflect.field(stage3D, "__vertexBuffer");
		if (vb == null) {
			return false;
		}
		quadVerts.set(0, quadW * 1.0);
		quadVerts.set(1, quadH * 1.0);
		quadVerts.set(6, quadH * 1.0);
		quadVerts.set(10, quadW * 1.0);
		vb.uploadFromVector(cast quadVerts, 0, 4);
		return true;
	}

	function syncStage3D(st:Starling, vpX:Int, vpY:Int, vpW:Int, vpH:Int, resFactorX:Float, resFactorY:Float):Bool {
		var stage3D = st.stage3D;
		if (stage == null || stage.window == null || stage3D == null) {
			return false;
		}
		if (cachedStage3D != stage3D) {
			detachContextListener();
			cachedStage3D = stage3D;
		}
		attachContextListener();

		if (stage3D.x != vpX) stage3D.x = vpX;
		if (stage3D.y != vpY) stage3D.y = vpY;

		var context:Context3D = stage3D.context3D != null ? stage3D.context3D : st._context;
		if (context == null) {
			return false;
		}

		// Keep Stage3D backbuffer independent of renderScale so StarlingHud & UI render at crisp native resolution.
		// Context3D.configureBackBuffer multiplies width/height by window scale when wantsBestResolution=true,
		// so pass logical (cfgW, cfgH) and compare against physical (bbW, bbH).
		var dpr = stage.window != null && stage.window.scale > 0 ? stage.window.scale : 1.0;
		var quadW = Math.round(vpW * dpr);
		var quadH = Math.round(vpH * dpr);
		var cfgW = Math.round(vpW * resFactorX);
		var cfgH = Math.round(vpH * resFactorY);

		var maxW = context.maxBackBufferWidth > 0 ? context.maxBackBufferWidth : 4096;
		var maxH = context.maxBackBufferHeight > 0 ? context.maxBackBufferHeight : 4096;
		if (cfgW * dpr > maxW || cfgH * dpr > maxH) {
			var clampFactor = Math.min(maxW / (cfgW * dpr), maxH / (cfgH * dpr));
			cfgW = Math.floor(cfgW * clampFactor);
			cfgH = Math.floor(cfgH * clampFactor);
		}
		if (cfgW < 64) cfgW = 64;
		if (cfgH < 64) cfgH = 64;
		var bbW = Std.int(cfgW * dpr);
		var bbH = Std.int(cfgH * dpr);

		var needsQuadScale = (bbW != quadW || bbH != quadH);
		var backbufferChanged = (context.backBufferWidth != bbW || context.backBufferHeight != bbH);
		var quadChanged = needsQuadScale && (lastQuadW != quadW || lastQuadH != quadH);
		var quadCleared = !needsQuadScale && customQuadActive;
		var reconfigured = false;

		if (backbufferChanged || quadChanged || quadCleared) {
			try {
				context.configureBackBuffer(cfgW, cfgH, st.antiAliasing, true, true);
				reconfigured = true;
				if (needsQuadScale || quadCleared) {
					if (uploadStage3DQuad(stage3D, quadW, quadH)) {
						customQuadActive = needsQuadScale;
						lastQuadW = quadW;
						lastQuadH = quadH;
					}
				} else {
					customQuadActive = false;
					lastQuadW = quadW;
					lastQuadH = quadH;
				}
				if (st.painter != null) {
					st.painter.refreshBackBufferSize(stage.contentsScaleFactor);
				}
			} catch (e:Dynamic) {
				if (logFn != null) {
					logFn("backbuffer reconfigure skipped: " + Std.string(e));
				}
			}
		} else if (pendingBackBufferRefresh > 0 && st.painter != null) {
			st.painter.refreshBackBufferSize(stage.contentsScaleFactor);
		}
		return reconfigured;
	}

	function updateStageLetterbox(stageW:Int, stageH:Int, maskX:Int, maskY:Int, maskW:Int, maskH:Int):Void {
		if (stage == null) {
			return;
		}

		var needBars = (maskX > 0 || maskY > 0 || (maskX + maskW) < stageW || (maskY + maskH) < stageH);
		if (!needBars) {
			if (letterboxOverlay != null && letterboxOverlay.visible) {
				letterboxOverlay.visible = false;
			}
			return;
		}

		if (letterboxOverlay == null) {
			letterboxOverlay = new Shape();
			letterboxOverlay.name = "display_tweaks_letterbox";
		}
		if (letterboxOverlay.parent != stage) {
			stage.addChild(letterboxOverlay);
		} else if (stage.getChildIndex(letterboxOverlay) != stage.numChildren - 1) {
			stage.setChildIndex(letterboxOverlay, stage.numChildren - 1);
		}
		letterboxOverlay.visible = true;

		if (lastLbStageW == stageW && lastLbStageH == stageH
			&& lastLbX == maskX && lastLbY == maskY && lastLbW == maskW && lastLbH == maskH) {
			return;
		}
		lastLbStageW = stageW;
		lastLbStageH = stageH;
		lastLbX = maskX;
		lastLbY = maskY;
		lastLbW = maskW;
		lastLbH = maskH;

		var g = letterboxOverlay.graphics;
		g.clear();
		g.beginFill(0x000000, 1.0);
		if (maskY > 0) {
			g.drawRect(0, 0, stageW, maskY);
		}
		var bottomY = maskY + maskH;
		if (bottomY < stageH) {
			g.drawRect(0, bottomY, stageW, stageH - bottomY);
		}
		if (maskX > 0) {
			g.drawRect(0, maskY, maskX, maskH);
		}
		var rightX = maskX + maskW;
		if (rightX < stageW) {
			g.drawRect(rightX, maskY, stageW - rightX, maskH);
		}
		g.endFill();
	}

	function disposeFlashResTarget():Void {
		if (flashResBitmap != null) {
			flashResBitmap.bitmapData = null;
		}
		if (flashResTarget != null) {
			try {
				@:privateAccess {
					if (flashResTarget.__texture != null) {
						flashResTarget.__texture.dispose();
						flashResTarget.__texture = null;
					}
				}
				flashResTarget.dispose();
			} catch (e:Dynamic) {
				if (logFn != null) {
					logFn("flashResTarget dispose skipped: " + Std.string(e));
				}
			}
			flashResTarget = null;
		}
		flashResRenderer = null;
	}

	function restoreFlashResRootRenderable():Void {
		if (flashResHiddenRoot) {
			if (facade != null && facade.scalingRoot != null) {
				@:privateAccess facade.scalingRoot.__renderable = true;
			}
			flashResHiddenRoot = false;
		}
	}

	function disableFlashResScaling():Void {
		flashResActive = false;
		restoreFlashResRootRenderable();
		if (flashResPre != null) {
			flashResPre.removeEventListener(RenderEvent.RENDER_OPENGL, onFlashResPreRender);
			if (flashResPre.parent != null) {
				flashResPre.parent.removeChild(flashResPre);
			}
			flashResPre = null;
		}
		if (flashResBitmap != null) {
			flashResBitmap.removeEventListener(RenderEvent.RENDER_OPENGL, onFlashResPostRender);
			flashResBitmap.bitmapData = null;
			if (flashResBitmap.parent != null) {
				flashResBitmap.parent.removeChild(flashResBitmap);
			}
			flashResBitmap = null;
		}
		disposeFlashResTarget();
		flashResW = 0;
		flashResH = 0;
	}

	function syncFlashResOrder():Void {
		if (!flashResActive || stage == null || facade == null || facade.scalingRoot == null || flashResPre == null || flashResBitmap == null) {
			return;
		}
		var root = facade.scalingRoot;
		if (root.parent != stage) {
			return;
		}
		if (flashResPre.parent != stage) {
			stage.addChild(flashResPre);
		}
		if (flashResBitmap.parent != stage) {
			stage.addChild(flashResBitmap);
		}
		var rootIdx = stage.getChildIndex(root);
		var preIdx = stage.getChildIndex(flashResPre);
		if (preIdx != rootIdx - 1) {
			var targetPre = preIdx < rootIdx ? rootIdx - 1 : rootIdx;
			stage.setChildIndex(flashResPre, targetPre);
		}
		rootIdx = stage.getChildIndex(root);
		var bmpIdx = stage.getChildIndex(flashResBitmap);
		if (bmpIdx != rootIdx + 1) {
			var targetBmp = bmpIdx > rootIdx ? rootIdx + 1 : rootIdx;
			stage.setChildIndex(flashResBitmap, targetBmp);
		}
		if (letterboxOverlay != null && letterboxOverlay.parent == stage
			&& stage.getChildIndex(letterboxOverlay) != stage.numChildren - 1) {
			stage.setChildIndex(letterboxOverlay, stage.numChildren - 1);
		}
	}

	function syncFlashResScaling(isFullCanvas:Bool, dpr:Float, lbX:Int, lbY:Int, lbW:Int, lbH:Int):Void {
		var want = isFullCanvas && lbW > 0 && lbH > 0
			&& (Math.abs(currentResFactorX - 1.0) > 0.002 || Math.abs(currentResFactorY - 1.0) > 0.002)
			&& stage != null && facade != null && facade.scalingRoot != null && facade.scalingRoot.parent == stage;
		if (!want) {
			disableFlashResScaling();
			return;
		}

		var fbW = Math.round(lbW * dpr * currentResFactorX);
		var fbH = Math.round(lbH * dpr * currentResFactorY);
		var rawMaxW:Null<Int> = @:privateAccess Graphics.maxTextureWidth;
		var rawMaxH:Null<Int> = @:privateAccess Graphics.maxTextureHeight;
		var maxTexW = (rawMaxW != null && rawMaxW > 0) ? rawMaxW : 4096;
		var maxTexH = (rawMaxH != null && rawMaxH > 0) ? rawMaxH : 4096;
		if (fbW > maxTexW || fbH > maxTexH) {
			var s = Math.min(maxTexW / fbW, maxTexH / fbH);
			fbW = Math.floor(fbW * s);
			fbH = Math.floor(fbH * s);
		}
		if (fbW < 64) fbW = 64;
		if (fbH < 64) fbH = 64;

		targetLbX = lbX;
		targetLbY = lbY;
		targetLbW = lbW;
		targetLbH = lbH;

		if (flashResTarget != null && (flashResW != fbW || flashResH != fbH)) {
			disposeFlashResTarget();
		}
		flashResW = fbW;
		flashResH = fbH;

		if (flashResPre == null) {
			flashResPre = new Sprite();
			flashResPre.name = "display_tweaks_flash_res_pre";
			flashResPre.mouseEnabled = false;
			flashResPre.mouseChildren = false;
			flashResPre.visible = true;
			flashResPre.addEventListener(RenderEvent.RENDER_OPENGL, onFlashResPreRender);
		}
		if (flashResBitmap == null) {
			flashResBitmap = new Bitmap(null, cast 2, true); // PixelSnapping.NEVER
			flashResBitmap.name = "display_tweaks_flash_res_bmp";
			flashResBitmap.smoothing = true;
			flashResBitmap.visible = true;
			flashResBitmap.addEventListener(RenderEvent.RENDER_OPENGL, onFlashResPostRender);
		}
		flashResBitmap.x = lbX;
		flashResBitmap.y = lbY;
		flashResBitmap.scaleX = lbW / fbW;
		flashResBitmap.scaleY = lbH / fbH;
		flashResBitmap.smoothing = true;

		flashResActive = true;
		syncFlashResOrder();
	}

	function onFlashResPreRender(ev:RenderEvent):Void {
		if (!flashResActive || stage == null || facade == null || facade.scalingRoot == null
			|| flashResBitmap == null || flashResW < 1 || flashResH < 1 || targetLbW < 1 || targetLbH < 1) {
			return;
		}
		var root = facade.scalingRoot;
		if (!root.visible) {
			flashResBitmap.visible = false;
			return;
		}
		var parentRenderer:OpenGLRenderer = Std.downcast(ev.renderer, OpenGLRenderer);
		if (parentRenderer == null) {
			return;
		}
		var context:Context3D = @:privateAccess parentRenderer.__context3D;
		if (context == null) {
			return;
		}

		var reqW = flashResW;
		var reqH = flashResH;
		if (flashResTarget == null || flashResTarget.width != reqW || flashResTarget.height != reqH) {
			disposeFlashResTarget();
			var rtt = context.createRectangleTexture(reqW, reqH, cast 1, true); // Context3DTextureFormat.BGRA
			flashResTarget = BitmapData.fromTexture(rtt);
			if (flashResTarget == null || flashResTarget.width < 1 || flashResTarget.height < 1) {
				return;
			}
			flashResW = flashResTarget.width;
			flashResH = flashResTarget.height;
		}
		if (flashResRenderer == null || @:privateAccess flashResRenderer.__context3D != context) {
			flashResRenderer = @:privateAccess new OpenGLRenderer(context, flashResTarget);
			@:privateAccess flashResRenderer.__worldTransform = new Matrix();
			@:privateAccess flashResRenderer.__worldColorTransform = new ColorTransform();
			@:privateAccess flashResRenderer.__worldAlpha = 1.0;
		}

		@:privateAccess {
			var cacheRTT = context.__state.renderToTexture;
			var cacheRTTDepthStencil = context.__state.renderToTextureDepthStencil;
			var cacheRTTAntiAlias = context.__state.renderToTextureAntiAlias;
			var cacheRTTSurfaceSelector = context.__state.renderToTextureSurfaceSelector;
			var cacheBlendMode = parentRenderer.__blendMode;

			parentRenderer.__suspendClipAndMask();
			flashResRenderer.__copyShader(parentRenderer);
			flashResRenderer.__stage = stage;
			flashResRenderer.__allowSmoothing = parentRenderer.__allowSmoothing;
			flashResRenderer.__pixelRatio = parentRenderer.__pixelRatio;
			flashResRenderer.__worldAlpha = 1.0;
			flashResRenderer.__worldColorTransform.__identity();

			var sx = flashResW / targetLbW;
			var sy = flashResH / targetLbH;
			flashResRenderer.__worldTransform.setTo(sx, 0, 0, sy, -targetLbX * sx, -targetLbY * sy);

			flashResTarget.__setUVRect(context, 0, 0, flashResW, flashResH);
			flashResRenderer.__setRenderTarget(flashResTarget);

			var renderedOk = false;
			try {
				var tex = flashResTarget.getTexture(context);
				context.setRenderToTexture(tex, true);
				context.setScissorRectangle(null);
				context.clear(0, 0, 0, 0, 1, 0, 0x07); // Context3DClearMask.ALL
				root.__renderable = true;
				flashResTarget.__drawGL(root, flashResRenderer);
				renderedOk = true;
			} catch (e:Dynamic) {
				if (logFn != null) {
					logFn("flashRes draw skipped: " + Std.string(e));
				}
			}

			parentRenderer.__blendMode = null;
			parentRenderer.__setBlendMode(cacheBlendMode != null ? cacheBlendMode : cast 10); // BlendMode.NORMAL
			parentRenderer.__copyShader(flashResRenderer);
			if (cacheRTT != null) {
				context.setRenderToTexture(cacheRTT, cacheRTTDepthStencil, cacheRTTAntiAlias, cacheRTTSurfaceSelector);
			} else {
				context.setRenderToBackBuffer();
			}
			parentRenderer.__resumeClipAndMask(flashResRenderer);
			parentRenderer.setViewport();

			if (renderedOk) {
				if (flashResBitmap.bitmapData != flashResTarget) {
					flashResBitmap.bitmapData = flashResTarget;
				}
				flashResBitmap.x = targetLbX;
				flashResBitmap.y = targetLbY;
				flashResBitmap.scaleX = targetLbW / flashResW;
				flashResBitmap.scaleY = targetLbH / flashResH;
				flashResBitmap.smoothing = true;
				flashResBitmap.visible = true;
				root.__renderable = false;
				flashResHiddenRoot = true;
			} else {
				flashResBitmap.visible = false;
				root.__renderable = true;
				flashResHiddenRoot = false;
			}
		}
	}

	function onFlashResPostRender(_:RenderEvent):Void {
		restoreFlashResRootRenderable();
	}

	function ensureOverlayIsolation(st:Starling, root:Sprite):Void {
		if (overlayDetached || st == null || root == null) {
			return;
		}
		try {
			var curNative:Dynamic = Reflect.field(st, "_nativeOverlay");
			if (curNative == root) {
				if (dummyOverlay == null) {
					dummyOverlay = new Sprite();
					dummyOverlay.name = "display_tweaks_starling_overlay_sink";
					dummyOverlay.visible = false;
					dummyOverlay.mouseEnabled = false;
					dummyOverlay.mouseChildren = false;
				}
				Reflect.setField(st, "_nativeOverlay", dummyOverlay);
				detachedStarling = st;
				overlayDetached = true;
			}
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("overlay isolation skipped: " + Std.string(e));
			}
		}
	}

	function restoreOverlayIsolation():Void {
		if (!overlayDetached || detachedStarling == null) {
			return;
		}
		try {
			if (facade != null && facade.scalingRoot != null) {
				Reflect.setField(detachedStarling, "_nativeOverlay", facade.scalingRoot);
			}
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("overlay restore skipped: " + Std.string(e));
			}
		}
		detachedStarling = null;
		overlayDetached = false;
	}

	inline function getStarling():Starling {
		if (facade != null && facade.starlingLayerManager != null) {
			var inst = facade.starlingLayerManager.starlingInstance;
			if (inst != null) {
				return inst;
			}
		}
		return Starling.current;
	}

	function resolveStarlingWorld():StarlingDisplayObject {
		if (cachedWorld != null && cachedWorld.stage != null) {
			return cachedWorld;
		}
		if (facade != null && facade.starlingLayerManager != null) {
			var w = @:privateAccess facade.starlingLayerManager.mWorld;
			if (w != null && w.stage != null) {
				cachedWorld = w;
				return cachedWorld;
			}
		}
		return null;
	}

	inline function isWorldScaleActive():Bool {
		// Bypass FragmentFilter overhead completely at 100% when sharpness=0% or Upscaler=Off.
		return Math.abs(currentRenderScale - 1.0) > 0.001
			|| (currentUpscalerMode != "off" && currentFilterSharpness > 0.5);
	}

	function computeWorldFilterResolution():Float {
		var dpr = (stage != null && stage.window != null && stage.window.scale > 0) ? stage.window.scale : 1.0;
		var isFullCanvas = (currentDisplayMode == "fullscreen" || currentDisplayMode == "borderless");
		var resFx = isFullCanvas ? currentResFactorX : 1.0;
		var resFy = isFullCanvas ? currentResFactorY : 1.0;
		var st = getStarling();
		var bbScale = (st != null && st.painter != null && st.painter.backBufferScaleFactor > 0) ? st.painter.backBufferScaleFactor : 1.0;
		var targetPixW = targetVpW * dpr * resFx;
		var targetPixH = targetVpH * dpr * resFy;
		var maxBbW = 4096.0;
		var maxBbH = 4096.0;
		if (st != null && st.stage3D != null) {
			var ctx = st.stage3D.context3D != null ? st.stage3D.context3D : st._context;
			if (ctx != null) {
				if (ctx.maxBackBufferWidth > 0) maxBbW = ctx.maxBackBufferWidth * 1.0;
				if (ctx.maxBackBufferHeight > 0) maxBbH = ctx.maxBackBufferHeight * 1.0;
			}
		}
		if (targetPixW > maxBbW || targetPixH > maxBbH) {
			var cf = Math.min(maxBbW / targetPixW, maxBbH / targetPixH);
			targetPixW *= cf;
			targetPixH *= cf;
		}
		var csf = (currentStarW > 0 && targetVpW > 0) ? (targetVpW * bbScale / currentStarW) : bbScale;
		var basePixW = currentStarW * csf;
		var basePixH = currentStarH * csf;
		var scaleToBb = (basePixW > 0 && basePixH > 0) ? Math.max(targetPixW / basePixW, targetPixH / basePixH) : (dpr / bbScale);
		return Math.max(0.05, Math.min(4.0, currentRenderScale * scaleToBb));
	}

	inline function isScreenSpaceLayer(ch:StarlingDisplayObject):Bool {
		return ch.name == "StarlingLayer_tween" || ch.name == "StarlingLayer_hud" || Reflect.field(ch, "mScreenSpace") == true;
	}

	function getWorldLayerSortIndex(ch:StarlingDisplayObject):Int {
		switch (ch.name) {
			case "StarlingLayer_ground": return 5;
			case "StarlingLayer_background": return 10;
			case "StarlingLayer_sorted": return 20;
			case "StarlingLayer_foreground": return 30;
			case "StarlingLayer_starlingOverlay": return 36;
			case "StarlingLayer_overfade": return 46;
			default:
				var idx:Dynamic = Reflect.field(ch, "mSortIndex");
				return Std.isOfType(idx, Int) ? (idx : Int) : 100;
		}
	}

	function syncStarlingRenderListener(st:Starling):Void {
		var world = cachedWorld != null ? cachedWorld : resolveStarlingWorld();
		if (!isWorldScaleActive() && (world == null || world.filter == null)) {
			detachPainterSyncHook();
		}
		var hasCustomRes = Math.abs(currentResFactorX - 1.0) > 0.002 || Math.abs(currentResFactorY - 1.0) > 0.002;
		var hasWorldFilter = (world != null && world.filter != null);
		var wantListener = (customWorld != null || isWorldScaleActive() || currentNeedExpand || hasCustomRes || lastInRunState == 1 || hasWorldFilter) && st != null;
		if (wantListener) {
			if (renderListenerStarling != st) {
				detachStarlingRenderListener();
				st.addEventListener("render", onStarlingPreRender);
				renderListenerStarling = st;
			}
		} else {
			detachStarlingRenderListener();
		}
	}

	function ensurePainterSyncHook(st:Starling):Void {
		if (st == null) {
			return;
		}
		var painter:Painter = Std.downcast(Reflect.field(st, "_painter"), Painter);
		if (painter == null) {
			st.makeCurrent();
			painter = Starling.painter;
		}
		if (painter == null) {
			return;
		}
		if (hookedPainter == painter && painterBatchHooks.length == 3) {
			var valid = true;
			for (entry in painterBatchHooks) {
				if (entry.bp != Reflect.field(painter, entry.field)) {
					valid = false;
					break;
				}
			}
			if (valid) {
				return;
			}
		}
		detachPainterSyncHook();
		for (fieldName in ["_batchProcessorSpec", "_batchProcessorCurr", "_batchProcessorPrev"]) {
			var bp = Std.downcast(Reflect.field(painter, fieldName), BatchProcessor);
			if (bp != null && bp.onBatchComplete != null) {
				var orig:Dynamic = bp.onBatchComplete;
				var wrapped = makeWrappedBatchComplete(painter, orig);
				bp.onBatchComplete = wrapped;
				painterBatchHooks.push({ field: fieldName, bp: bp, orig: orig, wrapped: wrapped });
			}
		}
		hookedPainter = painter;
	}

	function detachPainterSyncHook():Void {
		for (entry in painterBatchHooks) {
			if (entry.bp != null && entry.bp.onBatchComplete != null) {
				entry.bp.onBatchComplete = entry.orig;
			}
		}
		painterBatchHooks.resize(0);
		hookedPainter = null;
	}

	function makeWrappedBatchComplete(painter:Painter, orig:Dynamic):Dynamic {
		return function(batch:Dynamic):Void {
			syncContextRenderTarget(painter);
			orig(batch);
		};
	}

	public static function syncContextRenderTarget(painter:Painter):Void {
		if (painter == null || painter.state == null) {
			return;
		}
		var ctx3d = painter.context;
		if (ctx3d == null) {
			return;
		}
		if (sCachedCtx3D != ctx3d) {
			sCachedCtx3D = ctx3d;
			sCachedCtxState = @:privateAccess ctx3d.__contextState;
			sCachedState = @:privateAccess ctx3d.__state;
			sCachedRttBase = null;
			sCachedRttFbo = null;
		}
		var cs = sCachedCtxState;
		var st = sCachedState;
		if (cs == null || st == null) {
			return;
		}
		var rtt = painter.state.renderTarget;
		var rttBase:TextureBase = rtt != null ? rtt.base : null;
		var curFbo:Dynamic = @:privateAccess cs.__currentGLFramebuffer;
		// OpenFL RectangleTexture.__getGLFramebuffer binds GL to the new texture without updating
		// __contextState.renderToTexture, so __flushGLFramebuffer can skip gl.bindFramebuffer.
		if (rttBase != null) {
			if (sCachedRttBase != rttBase || sCachedRttFbo == null) {
				sCachedRttBase = rttBase;
				sCachedRttFbo = @:privateAccess rttBase.__glFramebuffer;
			}
			if (cs.renderToTexture == rttBase && curFbo != sCachedRttFbo) {
				cs.renderToTexture = null;
			}
		} else {
			var primaryFbo:Dynamic = @:privateAccess st.__primaryGLFramebuffer;
			if (cs.renderToTexture == null && curFbo != primaryFbo) {
				@:privateAccess cs.__currentGLFramebuffer = null;
			}
		}
	}

	function detachStarlingRenderListener():Void {
		if (renderListenerStarling != null) {
			renderListenerStarling.removeEventListener("render", onStarlingPreRender);
			renderListenerStarling = null;
		}
	}

	static function extractColorMatrix(filter:Null<FragmentFilter>):Null<Array<Float>> {
		var cm = Std.downcast(filter, ColorMatrixFilter);
		if (cm == null || cm.matrix == null || cm.matrix.length < 20) {
			return null;
		}
		return [for (i in 0...20) cm.matrix[i]];
	}

	function onStarlingPreRender(_:StarlingEvent):Void {
		var st = renderListenerStarling != null ? renderListenerStarling : getStarling();
		if (st == null || st.root == null) {
			return;
		}
		if (st.painter != null) {
			syncContextRenderTarget(st.painter);
		}
		syncFadeWash();
		syncTweenLayerOffset();
		if (Math.abs(currentResFactorX - 1.0) > 0.002 || Math.abs(currentResFactorY - 1.0) > 0.002) {
			if (syncStage3D(st, targetVpX, targetVpY, targetVpW, targetVpH, currentResFactorX, currentResFactorY) && st.painter != null) {
				st.painter.clear(st.stage != null ? st.stage.color : 0xFF000000, 1.0);
			}
		}

		var prevWorld = cachedWorld;
		var world = resolveStarlingWorld();
		if (world != null && world != prevWorld) {
			syncStarlingWorldOffset(st);
			return;
		}

		if (customWorld != null) {
			var rootContainer = Std.downcast(st.root, StarlingContainer);
			if (rootContainer != null && (rootContainer.numChildren != cachedStarRootCount
				|| customWorld.parent != rootContainer
				|| rootContainer.numChildren == 0
				|| rootContainer.getChildAt(0) != customWorld
				|| customWorld.filter != worldFilter
				|| worldFilter == null
				|| worldFilter.disposed
				|| Math.abs(worldFilter.resolution - cachedWorldFilterRes) > 0.001)) {
				syncStarlingWorldOffset(st);
			}
		} else if (world != null) {
			if (isWorldScaleActive()) {
				if (world.filter == null) {
					// Revive cleared mWorld.filter via saturateWorld(null): drop death matrix and re-attach upscaler.
					activeDeathColorMatrix = null;
					if (worldFilter != null && worldFilter.disposed) {
						worldFilter = null;
					}
					applyWorldFilter(st, world);
				} else if (world.filter != worldFilter) {
					// Death (or another game ColorMatrixFilter) replaced mWorld.filter and disposed the old filter.
					var deathMat = extractColorMatrix(world.filter);
					if (deathMat != null) {
						activeDeathColorMatrix = deathMat;
						var oldGameFilter = world.filter;
						world.filter = null;
						oldGameFilter.dispose();
					}
					if (worldFilter != null && worldFilter.disposed) {
						worldFilter = null;
					}
					applyWorldFilter(st, world);
				} else if (worldFilter == null || worldFilter.disposed || Math.abs(worldFilter.resolution - cachedWorldFilterRes) > 0.001) {
					applyWorldFilter(st, world);
				}
				if (worldFilter != null && !worldFilter.disposed) {
					worldFilter.setColorMatrix(activeDeathColorMatrix);
					if (!worldFilter.alwaysDrawToBackBuffer) {
						worldFilter.alwaysDrawToBackBuffer = true;
					}
					world.setRequiresRedraw();
				}
			} else if (world.filter != null) {
				ensurePainterSyncHook(st);
				if (!world.filter.alwaysDrawToBackBuffer) {
					world.filter.alwaysDrawToBackBuffer = true;
				}
				if (world.filter.resolution != 1.0) {
					world.filter.resolution = 1.0;
				}
				world.setRequiresRedraw();
			} else {
				detachPainterSyncHook();
			}
		}
	}

	function clearWorldFilter(target:StarlingDisplayObject):Void {
		var savedDeath = activeDeathColorMatrix;
		if (worldFilter != null) {
			if (target != null && target.filter == worldFilter) {
				target.filter = null;
			}
			if (!worldFilter.disposed) {
				worldFilter.dispose();
			}
			worldFilter = null;
		}
		if (savedDeath != null && target != null && target.stage != null && target.filter == null && !isWorldScaleActive()) {
			var fvCls = Type.resolveClass("openfl._Vector.FloatVector");
			if (fvCls != null) {
				var matVec = Type.createInstance(fvCls, [0, false, savedDeath, false]);
				var restored = new ColorMatrixFilter(cast matVec);
				restored.alwaysDrawToBackBuffer = true;
				target.filter = restored;
				target.setRequiresRedraw();
			}
			activeDeathColorMatrix = null;
		} else if (target == null || target.filter == null) {
			activeDeathColorMatrix = null;
		}
		if (!isWorldScaleActive() && (target == null || target.filter == null)) {
			detachPainterSyncHook();
		}
	}

	function applyWorldFilter(st:Starling, target:StarlingDisplayObject):Void {
		ensurePainterSyncHook(st);
		if (target == null) {
			return;
		}
		var filterRes = cachedWorldFilterRes;
		if (target.filter != null && target.filter != worldFilter) {
			var deathMat = extractColorMatrix(target.filter);
			if (deathMat != null) {
				activeDeathColorMatrix = deathMat;
				var oldFilter = target.filter;
				target.filter = null;
				oldFilter.dispose();
			} else {
				// Unknown custom filter: respect it and scale its resolution.
				if (Math.abs(target.filter.resolution - filterRes) > 0.001) {
					target.filter.resolution = filterRes;
				}
				return;
			}
		}
		if (worldFilter != null && worldFilter.disposed) {
			worldFilter = null;
		}
		if (worldFilter == null) {
			if (st.stage3D == null) {
				return;
			}
			st.makeCurrent();
			worldFilter = new WorldUpscaleFilter(logFn);
		}
		worldFilter.configure(currentUpscalerMode, currentFilterSharpness);
		worldFilter.setColorMatrix(activeDeathColorMatrix);
		if (Math.abs(worldFilter.resolution - filterRes) > 0.001) {
			worldFilter.resolution = filterRes;
		}
		if (target.filter != worldFilter) {
			target.filter = worldFilter;
		}
	}

	function ensureCustomWorldWrapped(rootContainer:StarlingContainer):WorldContainerSprite {
		if (customWorld == null) {
			customWorld = new WorldContainerSprite();
		}
		var needsScan = (customWorld.parent != rootContainer)
			|| (rootContainer.numChildren != cachedStarRootCount)
			|| (rootContainer.numChildren == 0 || rootContainer.getChildAt(0) != customWorld);

		if (customWorld.parent != rootContainer) {
			rootContainer.addChildAt(customWorld, 0);
		}

		if (needsScan) {
			tempMoveLayers.resize(0);
			screenSpaceLayers.resize(0);
			for (i in 0...rootContainer.numChildren) {
				var ch = rootContainer.getChildAt(i);
				if (ch == customWorld) {
					continue;
				}
				if (isScreenSpaceLayer(ch)) {
					screenSpaceLayers.push(ch);
				} else {
					tempMoveLayers.push(ch);
				}
			}
			for (ch in tempMoveLayers) {
				var sortIdx = getWorldLayerSortIndex(ch);
				var insertAt = customWorld.numChildren;
				for (j in 0...customWorld.numChildren) {
					if (getWorldLayerSortIndex(customWorld.getChildAt(j)) > sortIdx) {
						insertAt = j;
						break;
					}
				}
				customWorld.addChildAt(ch, insertAt);
			}
			tempMoveLayers.resize(0);
			if (customWorld.parent == rootContainer && rootContainer.getChildIndex(customWorld) != 0) {
				rootContainer.setChildIndex(customWorld, 0);
			}
			cachedStarRootCount = rootContainer.numChildren;
		}
		return customWorld;
	}

	function unwrapCustomWorld(st:Starling):Void {
		if (customWorld == null) {
			return;
		}
		clearWorldFilter(customWorld);
		var rootContainer = (st != null && st.root != null) ? Std.downcast(st.root, StarlingContainer) : null;
		if (rootContainer != null && customWorld.parent == rootContainer) {
			var insertAt = rootContainer.getChildIndex(customWorld);
			while (customWorld.numChildren > 0) {
				var ch = customWorld.getChildAt(0);
				rootContainer.addChildAt(ch, insertAt);
				insertAt++;
			}
		}
		if (customWorld.parent != null) {
			customWorld.parent.removeChild(customWorld, false);
		}
		if (customWorld.numChildren == 0) {
			customWorld.dispose();
		}
		customWorld = null;
		cachedStarRootCount = -1;
	}

	function syncStarlingWorldOffset(st:Starling):Void {
		if (st == null || st.root == null) {
			return;
		}
		var world = resolveStarlingWorld();
		var wantScale = isWorldScaleActive();

		if (world != null) {
			unwrapCustomWorld(st);
			if (!mobileManagedLayout) {
				if (world.x != targetWorldOffX) world.x = targetWorldOffX;
				if (world.y != targetWorldOffY) world.y = targetWorldOffY;
				if (st.root.x != 0) st.root.x = 0;
				if (st.root.y != 0) st.root.y = 0;
			}

			if (wantScale) {
				applyWorldFilter(st, world);
			} else {
				clearWorldFilter(world);
				if (world.filter != null) {
					ensurePainterSyncHook(st);
					if (!world.filter.alwaysDrawToBackBuffer) {
						world.filter.alwaysDrawToBackBuffer = true;
					}
					if (world.filter.resolution != 1.0) {
						world.filter.resolution = 1.0;
					}
					world.setRequiresRedraw();
				}
			}
			if (!mobileManagedLayout) {
				syncTweenLayerOffset();
			}
			syncStarlingRenderListener(st);
			return;
		}

		var rootContainer = Std.downcast(st.root, StarlingContainer);
		if (rootContainer == null) {
			syncTweenLayerOffset();
			return;
		}

		if (wantScale) {
			// Legacy/V18 build with Render Scale != 100%: wrap only world layers inside customWorld + FragmentFilter
			// so StarlingLayer_tween and StarlingLayer_hud render directly on st.root at crisp native resolution.
			var wrapper = ensureCustomWorldWrapped(rootContainer);
			if (wrapper.x != targetWorldOffX) wrapper.x = targetWorldOffX;
			if (wrapper.y != targetWorldOffY) wrapper.y = targetWorldOffY;
			if (rootContainer.x != 0) rootContainer.x = 0;
			if (rootContainer.y != 0) rootContainer.y = 0;
			for (layer in screenSpaceLayers) {
				if (layer.name == "StarlingLayer_tween") {
					continue;
				}
				if (layer.x != 0) layer.x = 0;
				if (layer.y != 0) layer.y = 0;
			}
			applyWorldFilter(st, wrapper);
			syncTweenLayerOffset();
			syncStarlingRenderListener(st);
			return;
		}

		// Render Scale == 100%: unwrap any wrapper for zero overhead and full RenderWorkers multithreading.
		unwrapCustomWorld(st);
		syncStarlingRenderListener(st);

		// Legacy/current build where StarlingLayers sit directly on st.root:
		// shifting st.root aligns all non-screenSpace layers cleanly without fighting syncWorldTransform(),
		// while counter-offsetting the 2 screen-space layers (tween/hud) keeps HUD & StarlingHudRoot aligned.
		if (rootContainer.x != targetWorldOffX) rootContainer.x = targetWorldOffX;
		if (rootContainer.y != targetWorldOffY) rootContainer.y = targetWorldOffY;

		if (rootContainer.numChildren != cachedStarRootCount) {
			cachedStarRootCount = rootContainer.numChildren;
			screenSpaceLayers.resize(0);
			for (i in 0...rootContainer.numChildren) {
				var ch = rootContainer.getChildAt(i);
				if (isScreenSpaceLayer(ch)) {
					screenSpaceLayers.push(ch);
				}
			}
		}

		var invX = -targetWorldOffX;
		var invY = -targetWorldOffY;
		for (layer in screenSpaceLayers) {
			if (layer.name == "StarlingLayer_tween") {
				continue;
			}
			if (layer.x != invX) layer.x = invX;
			if (layer.y != invY) layer.y = invY;
		}
		syncTweenLayerOffset();
	}

	function syncRunStateVisuals(force:Bool = false):Void {
		if (facade == null || facade.scalingRoot == null) {
			return;
		}
		var inRun = (facade.mainStateMachine != null && facade.mainStateMachine.currentStateName == "RunState") ? 1 : 0;
		var root = facade.scalingRoot;
		if (!force && inRun == lastInRunState && root.numChildren == cachedFlashRootCount) {
			return;
		}
		lastInRunState = inRun;

		// Update cached side artwork (left.jpg / right.jpg) and OutOufBoundLetterbox visibility
		if (root.numChildren != cachedFlashRootCount) {
			cachedFlashRootCount = root.numChildren;
			cachedLetterbox = root.getChildByName("OutOufBoundLetterbox");
			sideArtObjects.resize(0);
			for (i in 0...root.numChildren) {
				var ch = root.getChildAt(i);
				if (ch == cachedLetterbox) continue;
				if (Std.isOfType(ch, Bitmap) && (ch.x < -10 || ch.x >= 1910)) {
					sideArtObjects.push(ch);
				}
			}
		}

		// In RunState + expanded FOV (Adaptive or Fullscreen Stretch with non-16:9 Aspect Ratio):
		// reveal expanded dungeon world edge-to-edge (hide letterbox + Town side wings) and anchor Dungeon HUD.
		var expandRun = (!mobileManagedLayout && inRun == 1 && currentNeedExpand);
		if (!mobileManagedLayout) {
			var hideStandardSideArt = (currentViewOption == "standard" && !currentKeepSideArt);
			if (cachedLetterbox != null) {
				var wantLb = !expandRun && !hideStandardSideArt;
				if (cachedLetterbox.visible != wantLb) {
					cachedLetterbox.visible = wantLb;
				}
			}
			var wantSideArt = !expandRun && !hideStandardSideArt;
			for (art in sideArtObjects) {
				if (art.visible != wantSideArt) {
					art.visible = wantSideArt;
				}
			}
		}

		// Ensure opaque Starling background clear alpha=0xFF so empty canvas regions never turn transparent/white.
		var st = getStarling();
		if (st != null) {
			if (!mobileManagedLayout && st.stage != null) {
				var wantColor:UInt = inRun == 1 ? 0xFF000000 : 0xFF1E0808;
				if (st.stage.color != wantColor) {
					st.stage.color = wantColor;
				}
			}
			syncStarlingRenderListener(st);
		}

		syncDungeonFov(inRun == 1);

		// Expand TileGrid visibility in RunState for Extended View OR Dungeon FOV > 100%,
		// and keep layerRenderWorkManager active for FOV < 100% so attack/zoom tweens sync before render.
		var needTileExpand = (inRun == 1 && (expandRun || currentDungeonFovPct > 100.5));
		var needFovSync = (inRun == 1 && Math.abs(currentDungeonFovPct - 100.0) > 0.1);
		currentNeedTileExpand = needTileExpand;
		if (!needTileExpand) {
			clearExtraTiles();
		}
		if (needTileExpand || needFovSync) {
			attachTileExpandTask();
		} else {
			detachTileExpandTask();
		}
		hudAnchor.sync(facade, inRun, currentNeedExpand, targetWorldOffX, targetWorldOffY, currentStarW,
			currentHudScale, currentHudSpreadRatio, safeInsetLeft, safeInsetTop, safeInsetRight, safeInsetBottom);
	}

	function updateStateWatch(active:Bool):Void {
		if (facade == null || facade.realClockWorkManager == null) {
			return;
		}
		if (active || pendingBackBufferRefresh > 0) {
			if (stateWatchTask == null) {
				stateWatchTask = facade.realClockWorkManager.doEveryFrame(onWatchTick, "DisplayScaleManager.watch");
			}
		} else if (stateWatchTask != null) {
			stateWatchTask.destroy();
			stateWatchTask = null;
		}
	}

	function onWatchTick(_:GameClock):Void {
		if (facade == null) {
			return;
		}
		restoreFlashResRootRenderable();
		syncFlashResOrder();
		var st = getStarling();
		if (st != null) {
			if (!overlayDetached) {
				ensureOverlayIsolation(st, facade.scalingRoot);
				if (overlayDetached) {
					setAdaptiveFallbackHooks(false);
				}
			}
			var world = resolveStarlingWorld();
			// When render-scale listener is attached with an active world container, onStarlingPreRender
			// verifies/repairs the wrapper & filter right before Starling renders (avoids double work per frame).
			if (renderListenerStarling != st || (customWorld == null && world == null)) {
				var root = st.root;
				if (root != null) {
					var needSync = world != null
						? (world.x != targetWorldOffX || world.y != targetWorldOffY)
						: false;
					if (!needSync && world == null) {
						var rootContainer = Std.downcast(root, StarlingContainer);
						needSync = rootContainer == null
							|| rootContainer.numChildren != cachedStarRootCount
							|| rootContainer.x != targetWorldOffX
							|| rootContainer.y != targetWorldOffY;
					}
					if (needSync) {
						syncStarlingWorldOffset(st);
					}
				}
			}
			if (pendingBackBufferRefresh > 0 && st.painter != null && stage != null) {
				pendingBackBufferRefresh--;
				st.painter.refreshBackBufferSize(stage.contentsScaleFactor);
				cachedWorldFilterRes = computeWorldFilterResolution();
				if (pendingBackBufferRefresh == 0 && !cachedNeedWatch) {
					updateStateWatch(false);
				}
			}
		}
		if (!mobileManagedLayout && currentNeedExpand) {
			syncFadeSprite(currentStarW, currentStarH);
			syncCutsceneLetterbox(currentStarW, currentStarH);
		}
		syncRunStateVisuals(false);
		if (tileExpandTask == null) {
			syncDungeonFov(lastInRunState == 1);
			if ((lastInRunState == 1 && (currentNeedExpand || Math.abs(currentHudScale - 1.0) > 0.001 || hasSafeInsets())) || hudAnchor.isAnchored()) {
				hudAnchor.sync(facade, lastInRunState, currentNeedExpand, targetWorldOffX, targetWorldOffY, currentStarW,
					currentHudScale, currentHudSpreadRatio, safeInsetLeft, safeInsetTop, safeInsetRight, safeInsetBottom);
			}
		}
	}

	function attachTileExpandTask():Void {
		if (tileExpandTask != null || facade == null || facade.layerRenderWorkManager == null) {
			return;
		}
		// layerRenderWorkManager runs in mainLoop strictly AFTER HeroGameObjectOwner.doVisibility and BEFORE syncStarlingWorld.
		tileExpandTask = facade.layerRenderWorkManager.doEveryFrame(onSyncExpandedTiles, "DisplayScaleManager.tiles");
	}

	inline function rectOverlaps(r:Rectangle, left:Float, top:Float, right:Float, bottom:Float):Bool {
		return r != null && r.width > 0 && r.height > 0
			&& r.x < right && (r.x + r.width) > left
			&& r.y < bottom && (r.y + r.height) > top;
	}

	function clearOuterFillers():Void {
		for (t in outerFillerList) {
			if (t != null && !t.isDestroyed) {
				try {
					if (t.isOnStage) {
						t.removeFromStage();
					}
					t.destroy();
				} catch (e:Dynamic) {
					if (logFn != null) {
						logFn("outer filler destroy skipped: " + Std.string(e));
					}
				}
			}
		}
		outerFillerList.resize(0);
		outerFillerTiles.clear();
		attemptedFillerCells.clear();
	}

	static inline function packCellKey(col:Int, row:Int):Int {
		return ((col + 32768) << 16) | ((row + 32768) & 0xFFFF);
	}

	static function noopTileInit(_:Tile):Void {}

	inline function resetTileCache():Void {
		clearOuterFillers();
		cachedFloor = null;
		cachedTileGrid = null;
		cachedTilesVec = null;
		cachedFillerId = null;
		cachedFillerIdFloor = null;
		cachedRawTileCount = -1;
		nonNullTiles.resize(0);
		lastTileVrX = Math.NaN;
	}

	function ensureVisibleFillerTiles(floor:DistributedDungeonFloor, tg:TileGrid, expLeft:Float, expTop:Float, expRight:Float, expBottom:Float):Void {
		if (floor == null || tg == null || nonNullTiles.length == 0) {
			return;
		}
		var dff:DungeonFloorFactory = @:privateAccess floor.mDungeonFloorFactory;
		var tf:TileFactory = dff != null ? dff.tileFactory : null;
		if (tf == null || tf.mFillerTiles == null || tf.mFillerTiles.length == 0) {
			return;
		}
		if (cachedFillerIdFloor != floor) {
			cachedFillerIdFloor = floor;
			var fillerDef:Dynamic = tf.mFillerTiles[0];
			var rawId:Dynamic = fillerDef != null ? Reflect.field(fillerDef, "id") : null;
			cachedFillerId = rawId != null ? Std.string(rawId) : null;
		}
		var fillerId = cachedFillerId;
		if (fillerId == null || fillerId.length == 0) {
			return;
		}
		var gridW:Int = Std.int(@:privateAccess tg.mGridWidth);
		var gridH:Int = Std.int(@:privateAccess tg.mGridHeight);
		if (gridW <= 0 || gridH <= 0) {
			return;
		}

		var minCol = Math.floor((expLeft + 900.0) / 900.0);
		var maxCol = Math.floor((expRight + 900.0) / 900.0);
		var minRow = Math.floor((expTop + 900.0) / 900.0);
		var maxRow = Math.floor((expBottom + 900.0) / 900.0);
		if ((maxCol - minCol) > 18 || (maxRow - minRow) > 18) {
			return;
		}

		for (row in minRow...(maxRow + 1)) {
			for (col in minCol...(maxCol + 1)) {
				var key = packCellKey(col, row);
				if (attemptedFillerCells.exists(key)) {
					continue;
				}
				var inGrid = (col >= 0 && col < gridW && row >= 0 && row < gridH);
				if (inGrid) {
					if (tg.getTileAtIndex((col : UInt), (row : UInt)) != null) {
						attemptedFillerCells.set(key, true);
						continue;
					}
				} else if (outerFillerTiles.exists(key)) {
					attemptedFillerCells.set(key, true);
					continue;
				}

				attemptedFillerCells.set(key, true);
				var usage = new DungeonTileUsage();
				usage.tileId = fillerId;
				usage.x = col * 900 - 900;
				usage.y = row * 900 - 900;

				try {
					if (inGrid) {
						var addInGrid:Dynamic = function(t:Tile):Void {
							if (t == null) return;
							if (tg.getTileAtIndex((col : UInt), (row : UInt)) == null) {
								tg.setTileAtPosition(t.position, t);
								nonNullTiles.push(t);
							}
						};
						tf.buildTile(usage, addInGrid, noopTileInit, floor, true);
					} else {
						var addOuter:Dynamic = function(t:Tile):Void {
							if (t == null) return;
							outerFillerTiles.set(key, t);
							outerFillerList.push(t);
						};
						tf.buildTile(usage, addOuter, noopTileInit, floor, true);
					}
				} catch (e:Dynamic) {
					if (logFn != null) {
						logFn("filler tile skipped: " + Std.string(e));
					}
				}
			}
		}
	}

	function detachTileExpandTask():Void {
		if (tileExpandTask != null) {
			tileExpandTask.destroy();
			tileExpandTask = null;
		}
		resetTileCache();
	}

	function onSyncExpandedTiles(_:GameClock):Void {
		if (facade == null || facade.camera == null || facade.hud == null) {
			return;
		}
		var st = getStarling();
		if (st == null || st.stage == null) {
			return;
		}
		if (lastInRunState == 1 && (currentNeedExpand || Math.abs(currentHudScale - 1.0) > 0.001 || hasSafeInsets() || hudAnchor.isAnchored())) {
			hudAnchor.sync(facade, lastInRunState, currentNeedExpand, targetWorldOffX, targetWorldOffY, currentStarW,
				currentHudScale, currentHudSpreadRatio, safeInsetLeft, safeInsetTop, safeInsetRight, safeInsetBottom);
		}
		syncDungeonFov(lastInRunState == 1);
		if (!currentNeedTileExpand) {
			return;
		}
		var vr:Rectangle = null;
		try {
			vr = facade.camera.visibleRectangle;
		} catch (e:Dynamic) {
			if (logFn != null) {
				logFn("visibleRectangle read skipped: " + Std.string(e));
			}
			return;
		}
		if (vr == null) {
			return;
		}

		var zoom = facade.camera.zoom;
		if (zoom <= 0) zoom = 1.0;
		var stStageW = st.stage.stageWidth;
		var stStageH = st.stage.stageHeight;

		// Expand actor/entity cull rectangle before ActorRenderer evaluates visibility on wide/tall viewports.
		if (@:privateAccess facade.camera.mHasCullRect) {
			var cull = @:privateAccess facade.camera.mCullRect;
			if (cull != null) {
				var padCullX = Math.max(0.0, (stStageW - DESIGN_W) * 0.5 / zoom);
				var padCullY = Math.max(0.0, (stStageH - DESIGN_H) * 0.5 / zoom);
				cull.setTo(vr.x - padCullX, vr.y - padCullY, vr.width + padCullX * 2.0, vr.height + padCullY * 2.0);
			}
		}

		var heroOwner = facade.hud.ownedHero;
		if (heroOwner == null) {
			return;
		}
		var floor = heroOwner.distributedDungeonFloor;
		if (floor == null) {
			return;
		}
		if (floor != cachedFloor || cachedTileGrid == null) {
			var tg = floor.tileGrid;
			if (tg == null) {
				return;
			}
			clearOuterFillers();
			cachedFloor = floor;
			cachedTileGrid = tg;
			cachedTilesVec = Reflect.field(tg, "mTiles");
			cachedRawTileCount = -1;
			lastTileVrX = Math.NaN;
		}
		var tiles:Vector<Tile> = cast cachedTilesVec;
		if (tiles == null) {
			return;
		}
		var rawLen = tiles.length;
		if (rawLen != cachedRawTileCount || nonNullTiles.length == 0) {
			cachedRawTileCount = rawLen;
			nonNullTiles.resize(0);
			for (i in 0...rawLen) {
				var tile = tiles[i];
				if (tile != null) {
					nonNullTiles.push(tile);
				}
			}
			lastTileVrX = Math.NaN;
		}
		if (nonNullTiles.length == 0) {
			return;
		}

		var vrX = vr.x;
		var vrY = vr.y;
		var vrW = vr.width;
		var vrH = vr.height;

		if (!Math.isNaN(lastTileVrX)
			&& vrX == lastTileVrX && vrY == lastTileVrY
			&& vrW == lastTileVrW && vrH == lastTileVrH
			&& zoom == lastTileZoom
			&& stStageW == lastTileStageW && stStageH == lastTileStageH) {
			var allExtrasAlive = true;
			for (t in extraVisibleTiles) {
				if (t != null && !t.isOnStage) {
					allExtrasAlive = false;
					break;
				}
			}
			if (allExtrasAlive) {
				return;
			}
		}

		lastTileVrX = vrX;
		lastTileVrY = vrY;
		lastTileVrW = vrW;
		lastTileVrH = vrH;
		lastTileZoom = zoom;
		lastTileStageW = stStageW;
		lastTileStageH = stStageH;

		var extraW = Math.max(0.0, (stStageW - DESIGN_W) * 0.5 / zoom) + 128.0;
		var extraH = Math.max(0.0, (stStageH - DESIGN_H) * 0.5 / zoom) + 128.0;
		var expLeft = vrX - extraW;
		var expTop = vrY - extraH;
		var expRight = vrX + vrW + extraW;
		var expBottom = vrY + vrH + extraH;
		var vrRight = vrX + vrW;
		var vrBottom = vrY + vrH;

		ensureVisibleFillerTiles(floor, cachedTileGrid, expLeft, expTop, expRight, expBottom);

		nextExtraTiles.resize(0);
		for (t in nonNullTiles) {
			if (t == null || t.isDestroyed) {
				continue;
			}
			var tb = t.bounds;
			if (rectOverlaps(tb, expLeft, expTop, expRight, expBottom)) {
				if (!t.isOnStage) {
					t.addToStage();
				}
				if (!rectOverlaps(tb, vrX, vrY, vrRight, vrBottom)) {
					nextExtraTiles.push(t);
				}
			}
		}

		for (ot in outerFillerList) {
			if (ot == null || ot.isDestroyed) {
				continue;
			}
			var ob = ot.bounds;
			if (rectOverlaps(ob, expLeft, expTop, expRight, expBottom)) {
				if (!ot.isOnStage) {
					ot.addToStage();
				}
			} else if (ot.isOnStage) {
				ot.removeFromStage();
			}
		}

		// Remove only previous extra tiles that have left expandedBounds and are outside vanilla vr
		for (prev in extraVisibleTiles) {
			if (prev != null && !prev.isDestroyed && prev.isOnStage) {
				var pb = prev.bounds;
				if (!rectOverlaps(pb, expLeft, expTop, expRight, expBottom)
					&& !rectOverlaps(pb, vrX, vrY, vrRight, vrBottom)) {
					prev.removeFromStage();
				}
			}
		}

		var swap = extraVisibleTiles;
		extraVisibleTiles = nextExtraTiles;
		nextExtraTiles = swap;
		nextExtraTiles.resize(0);
	}

	function clearExtraTiles():Void {
		if (extraVisibleTiles.length == 0) {
			resetTileCache();
			return;
		}
		var vr:Rectangle = null;
		if (facade != null && facade.camera != null && lastInRunState == 1) {
			try {
				vr = facade.camera.visibleRectangle;
			} catch (e:Dynamic) {
				if (logFn != null) {
					logFn("clearExtraTiles vr skipped: " + Std.string(e));
				}
			}
		}
		for (t in extraVisibleTiles) {
			if (t != null && !t.isDestroyed && t.isOnStage && (vr == null || t.bounds == null || !t.bounds.intersects(vr))) {
				try {
					t.removeFromStage();
				} catch (e:Dynamic) {
					if (logFn != null) {
						logFn("tile remove skipped: " + Std.string(e));
					}
				}
			}
		}
		extraVisibleTiles.resize(0);
		resetTileCache();
	}

	function setAdaptiveFallbackHooks(active:Bool):Void {
		if (active == adaptiveFallbackActive || stage == null) {
			return;
		}
		adaptiveFallbackActive = active;
		if (active) {
			stage.addEventListener(Event.ENTER_FRAME, onAdaptiveFallbackSync, false, -1);
			stage.addEventListener(Event.EXIT_FRAME, onAdaptiveFallbackSync, false, 0);
		} else {
			stage.removeEventListener(Event.ENTER_FRAME, onAdaptiveFallbackSync);
			stage.removeEventListener(Event.EXIT_FRAME, onAdaptiveFallbackSync);
		}
	}

	function onAdaptiveFallbackSync(_:Event):Void {
		if (facade == null) {
			return;
		}
		var root = facade.scalingRoot;
		if (root != null) {
			if (root.x != targetRootX) root.x = targetRootX;
			if (root.y != targetRootY) root.y = targetRootY;
			if (root.scaleX != targetRootScaleX) root.scaleX = targetRootScaleX;
			if (root.scaleY != targetRootScaleY) root.scaleY = targetRootScaleY;
		}
		@:privateAccess facade.mViewScale = Math.min(targetRootScaleX, targetRootScaleY);
		var st = getStarling();
		if (st != null) {
			syncStarlingWorldOffset(st);
		}
	}

	function attachContextListener():Void {
		if (!contextListenerAttached && cachedStage3D != null) {
			cachedStage3D.addEventListener(Event.CONTEXT3D_CREATE, onContextCreated, false, -100);
			contextListenerAttached = true;
		}
	}

	function detachContextListener():Void {
		if (contextListenerAttached && cachedStage3D != null) {
			cachedStage3D.removeEventListener(Event.CONTEXT3D_CREATE, onContextCreated);
			contextListenerAttached = false;
		}
	}

	function ensureTextOffsetHook(active:Bool):Void {
		if (!active) {
			if (hookedScalingRoot != null && textAddedHooked) {
				hookedScalingRoot.removeEventListener(Event.ADDED, onScalingRootAdded);
			}
			hookedScalingRoot = null;
			textAddedHooked = false;
			pendingTextNodes.resize(0);
			pendingFullTextNormalize = false;
			return;
		}
		var root:DisplayObjectContainer = (facade != null) ? facade.scalingRoot : null;
		if (hookedScalingRoot == root && textAddedHooked) {
			return;
		}
		if (hookedScalingRoot != null && textAddedHooked) {
			hookedScalingRoot.removeEventListener(Event.ADDED, onScalingRootAdded);
		}
		hookedScalingRoot = root;
		textAddedHooked = false;
		if (root != null) {
			root.addEventListener(Event.ADDED, onScalingRootAdded);
			textAddedHooked = true;
		}
	}

	function onScalingRootAdded(ev:Event):Void {
		if (Math.abs(targetRootScaleX - 1.0) <= 0.001 && Math.abs(targetRootScaleY - 1.0) <= 0.001) {
			return;
		}
		if (!pendingFullTextNormalize) {
			var targetObj:DisplayObject = ev != null ? Std.downcast(ev.target, DisplayObject) : null;
			if (targetObj != null && pendingTextNodes.length < 32) {
				pendingTextNodes.push(targetObj);
			} else {
				pendingFullTextNormalize = true;
				pendingTextNodes.resize(0);
			}
		}
		scheduleTextNormalize(false);
	}

	function scheduleTextNormalize(fullTree:Bool = true):Void {
		if (fullTree) {
			pendingFullTextNormalize = true;
			pendingTextNodes.resize(0);
		}
		if (textNormalizeScheduled || stage == null) {
			return;
		}
		textNormalizeScheduled = true;
		stage.addEventListener(Event.ENTER_FRAME, onFlushTextNormalize);
	}

	function onFlushTextNormalize(_:Event):Void {
		textNormalizeScheduled = false;
		if (stage != null) {
			stage.removeEventListener(Event.ENTER_FRAME, onFlushTextNormalize);
		}
		var doFull = pendingFullTextNormalize;
		pendingFullTextNormalize = false;
		if (doFull) {
			pendingTextNodes.resize(0);
			if (facade != null && facade.scalingRoot != null) {
				normalizeTextOffsetsInTree(facade.scalingRoot);
			}
			return;
		}
		for (i in 0...pendingTextNodes.length) {
			var node = pendingTextNodes[i];
			if (node != null && node.stage != null) {
				normalizeTextOffsetsInTree(node);
			}
		}
		pendingTextNodes.resize(0);
	}

	// OpenFL DisplayObjectRenderer subtracts unscaled TextField.__offsetX/__offsetY when rendering filtered TextFields,
	// which shifts SWF dynamic text whenever scalingRoot.scale != 1.0. Bake static offsets into __transform cleanly.
	function normalizeTextOffsetsInTree(obj:DisplayObject):Void {
		if (obj == null) {
			return;
		}
		if (Std.isOfType(obj, TextField)) {
			var tf:TextField = cast obj;
			var p = tf.parent;
			var isMultiFrameMc = p != null && Std.isOfType(p, MovieClip) && (cast(p, MovieClip)).totalFrames > 1;
			if (!isMultiFrameMc) {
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
			}
			return;
		}
		if (Std.isOfType(obj, DisplayObjectContainer)) {
			var container:DisplayObjectContainer = cast obj;
			var count = container.numChildren;
			for (i in 0...count) {
				normalizeTextOffsetsInTree(container.getChildAt(i));
			}
		}
	}

	public function destroy():Void {
		disableFlashResScaling();
		setAdaptiveFallbackHooks(false);
		detachContextListener();
		detachStarlingRenderListener();
		clearExtraTiles();
		detachTileExpandTask();
		if (stage != null && textNormalizeScheduled) {
			stage.removeEventListener(Event.ENTER_FRAME, onFlushTextNormalize);
		}
		textNormalizeScheduled = false;
		if (hookedScalingRoot != null && textAddedHooked) {
			hookedScalingRoot.removeEventListener(Event.ADDED, onScalingRootAdded);
		}
		hookedScalingRoot = null;
		textAddedHooked = false;
		pendingTextNodes.resize(0);
		pendingFullTextNormalize = false;
		if (stateWatchTask != null) {
			stateWatchTask.destroy();
			stateWatchTask = null;
		}
		restoreDungeonFov();
		hudAnchor.destroy();
		restoreOverlayIsolation();

		currentNeedExpand = false;
		currentKeepSideArt = true;
		currentDungeonFovPct = 100.0;
		currentHudScale = 1.0;
		currentHudSpreadRatio = 0.0;
		safeInsetLeft = 0.0;
		safeInsetTop = 0.0;
		safeInsetRight = 0.0;
		safeInsetBottom = 0.0;
		targetWorldOffX = 0.0;
		targetWorldOffY = 0.0;
		currentStarW = 1920;
		currentStarH = 1080;
		currentRenderScale = 1.0;
		currentUpscalerMode = "off";
		currentFilterSharpness = 0.0;

		syncPopupCurtain(1920, 1080);
		syncFadeWash();
		syncTweenLayerOffset();
		syncFadeSprite(1920, 1080);
		syncCutsceneLetterbox(1920, 1080);
		lastFadeSprite = null;
		lastCutsceneEff = null;
		lastCutsceneLb = null;

		if (orientationListenerAttached) {
			if (Application.current != null) {
				Application.current.onDisplayOrientationChange.remove(onMobileOrientationChange);
			}
			orientationListenerAttached = false;
		}
		if (stage != null) {
			stage.removeEventListener(Event.RESIZE, onStageResize);
			if (letterboxOverlay != null && letterboxOverlay.parent == stage) {
				stage.removeChild(letterboxOverlay);
			}
		}
		letterboxOverlay = null;
		dummyOverlay = null;

		var st = cachedStarling != null ? cachedStarling : getStarling();
		detachPainterSyncHook();
		clearWorldFilter(cachedWorld);
		unwrapCustomWorld(st);
		if (worldFilter != null) {
			clearWorldFilter(worldFilter.target);
			if (worldFilter != null) {
				if (!worldFilter.disposed) {
					worldFilter.dispose();
				}
				worldFilter = null;
			}
		}
		activeDeathColorMatrix = null;

		if (cachedWorld != null) {
			if (cachedWorld.filter != null && cachedWorld.filter.resolution != 1.0) {
				cachedWorld.filter.resolution = 1.0;
			}
			cachedWorld.x = 0;
			cachedWorld.y = 0;
			cachedWorld = null;
		}
		if (st != null && st.root != null) {
			st.root.x = 0;
			st.root.y = 0;
		}
		for (layer in screenSpaceLayers) {
			layer.x = 0;
			layer.y = 0;
		}
		screenSpaceLayers.resize(0);
		tempMoveLayers.resize(0);

		if (cachedLetterbox != null) {
			cachedLetterbox.visible = true;
			cachedLetterbox = null;
		}
		for (art in sideArtObjects) {
			art.visible = true;
		}
		sideArtObjects.resize(0);

		if (!mobileManagedLayout && st != null && st.stage != null) {
			st.stage.stageWidth = 1920;
			st.stage.stageHeight = 1080;
			st.stage.color = 0;
		}
		if (!mobileManagedLayout && stage != null) {
			var stageW = stage.stageWidth;
			var stageH = stage.stageHeight;
			var s = Math.min(stageW / DESIGN_W, stageH / DESIGN_H);
			var w = Math.round(DESIGN_W * s);
			var h = Math.round(DESIGN_H * s);
			var x = Math.round((stageW - w) * 0.5);
			var y = Math.round((stageH - h) * 0.5);
			if (facade != null && facade.scalingRoot != null) {
				facade.scalingRoot.x = x;
				facade.scalingRoot.y = y;
				facade.scalingRoot.scaleX = s;
				facade.scalingRoot.scaleY = s;
			}
			if (facade != null) {
				@:privateAccess facade.mViewScale = s;
			}
			if (st != null) {
				st.viewPort = new Rectangle(x, y, w, h);
				if (stage.window != null && st.stage3D != null) {
					st.stage3D.x = x;
					st.stage3D.y = y;
					if (st.stage3D.context3D != null && st.contextValid && w >= 64 && h >= 64) {
						try {
							var dpr = stage.window.scale > 0 ? stage.window.scale : 1.0;
							var rw = Math.round(w * dpr);
							var rh = Math.round(h * dpr);
							st.stage3D.context3D.configureBackBuffer(w, h, st.antiAliasing, true, true);
							if (customQuadActive) {
								uploadStage3DQuad(st.stage3D, rw, rh);
								customQuadActive = false;
							}
						} catch (e:Dynamic) {
							if (logFn != null) {
								logFn("restore backbuffer failed: " + Std.string(e));
							}
						}
					}
				}
			}
		}

		sCachedCtx3D = null;
		sCachedCtxState = null;
		sCachedState = null;
		sCachedRttBase = null;
		sCachedRttFbo = null;
		cachedStarling = null;
		cachedStage3D = null;
		facade = null;
		stage = null;
		settings = null;
	}
}
