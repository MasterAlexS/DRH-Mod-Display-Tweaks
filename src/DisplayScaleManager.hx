package mods.display_tweaks;

import brain.clock.GameClock;
import brain.workLoop.Task;
import dungeon.Tile;
import dungeon.TileGrid;
import facade.DBFacade;
import openfl.display.Bitmap;
import openfl.display.DisplayObject;
import openfl.display.Shape;
import openfl.display.Sprite;
import openfl.display.Stage;
import openfl.display.Stage3D;
import openfl.display3D.Context3D;
import openfl.display3D.VertexBuffer3D;
import openfl.events.Event;
import openfl.geom.Rectangle;
import starling.core.Starling;
import starling.display.DisplayObject as StarlingDisplayObject;
import starling.display.DisplayObjectContainer as StarlingContainer;
import starling.display.Sprite as StarlingSprite;
import starling.events.Event as StarlingEvent;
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

	var cachedStarling:Starling;
	var cachedStage3D:Stage3D;
	var cachedWorld:StarlingDisplayObject;
	var cachedWorldResolved:Bool = false;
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

	// World-only Render Scale container & filter (keeps StarlingHud and Flash UI crisp at native resolution).
	var customWorld:WorldContainerSprite;
	var worldFilter:FragmentFilter;
	var renderListenerStarling:Starling;

	// Guards OpenFL Context3D.__contextState.renderToTexture against child FilterHelper allocations while worldRTT is active.
	var hookedPainter:Painter;
	var painterBatchHooks:Array<{ field:String, bp:BatchProcessor, orig:Dynamic, wrapped:Dynamic }> = [];
	var cachedCtx3D:Context3D;
	var cachedCtxState:Dynamic;

	// Opaque black stage framing overlay masking out-of-bounds artwork around boxRect (or 16:9 viewport in Standard).
	var letterboxOverlay:Shape;
	var lastLbStageW:Int = -1;
	var lastLbStageH:Int = -1;
	var lastLbX:Int = -1;
	var lastLbY:Int = -1;
	var lastLbW:Int = -1;
	var lastLbH:Int = -1;

	// Side artwork (left.jpg / right.jpg from DBFacade.loadBackground) cached from scalingRoot.
	var sideArtObjects:Array<DisplayObject> = [];
	var cachedFlashRootCount:Int = -1;

	// Preallocated FloatVector (20 floats: x,y,z,u,v * 4) created via Type.resolveClass for cppia compatibility.
	var quadVerts:Dynamic;

	// Target transform values applied cleanly when Adaptive/Stretch framing differs from native 16:9.
	var targetRootX:Float = 0;
	var targetRootY:Float = 0;
	var targetRootScaleX:Float = 1;
	var targetRootScaleY:Float = 1;
	var targetWorldOffX:Float = 0;
	var targetWorldOffY:Float = 0;
	var currentNeedExpand:Bool = false;
	var currentViewOption:String = "standard";
	var currentRenderScale:Float = 1.0;
	var currentResFactorX:Float = 1.0;
	var currentResFactorY:Float = 1.0;
	var currentDisplayMode:String = "default";
	var cachedWorldFilterRes:Float = 1.0;
	var cachedNeedWatch:Bool = false;

	// Adaptive fallback hooks (active only if _nativeOverlay isolation wasn't applied) + RunState sync.
	var adaptiveFallbackActive:Bool = false;
	var stateWatchTask:Task;
	var tileExpandTask:Task;
	var lastInRunState:Int = -1; // -1 uninitialized, 0 Town/Menu, 1 RunState
	var extraVisibleTiles:Array<Tile> = [];
	var nextExtraTiles:Array<Tile> = [];
	var nonNullTiles:Array<Tile> = [];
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

		// Negative priority runs strictly AFTER Facade.updateScaling (0)
		stage.addEventListener(Event.RESIZE, onStageResize, false, -100);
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

		var displayMode = settings.getDisplayMode();
		var targetAspect = settings.getAspectRatioFloat();
		var resW = settings.getResolutionWidth();
		var resH = settings.getResolutionHeight();
		var viewOption = settings.getViewOption();
		var renderScale = settings.getRenderScale();
		currentViewOption = viewOption;
		currentRenderScale = renderScale;
		currentDisplayMode = displayMode;

		// 1. Determine the outer active canvas box inside stageW x stageH.
		// In Fullscreen + Stretch, fill the full monitor surface edge-to-edge (zero black bars)
		// and stretch the targetAspect canvas inside it.
		var boxX:Int = 0;
		var boxY:Int = 0;
		var boxW:Int = stageW;
		var boxH:Int = stageH;

		if (displayMode == "fullscreen" && viewOption != "stretch" && targetAspect > 0) {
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
			if (displayMode == "fullscreen" && targetAspect > 0) {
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

		targetRootX = rootX;
		targetRootY = rootY;
		targetRootScaleX = rootScaleX;
		targetRootScaleY = rootScaleY;
		targetWorldOffX = worldOffX;
		targetWorldOffY = worldOffY;
		currentNeedExpand = needExpand;
		currentResFactorX = (displayMode == "fullscreen" && boxW > 0) ? (resW / boxW) : 1.0;
		currentResFactorY = (displayMode == "fullscreen" && boxH > 0) ? (resH / boxH) : 1.0;
		cachedWorldFilterRes = computeWorldFilterResolution();
		cachedNeedWatch = needExpand || isWorldScaleActive();
		lastTileVrX = Math.NaN;

		// 3. Apply Flash scalingRoot transform.
		var root = facade.scalingRoot;
		if (root != null) {
			if (root.x != rootX) root.x = rootX;
			if (root.y != rootY) root.y = rootY;
			if (root.scaleX != rootScaleX) root.scaleX = rootScaleX;
			if (root.scaleY != rootScaleY) root.scaleY = rootScaleY;
		}

		// Mask everything outside the active canvas (prevents off-stage UI / left.jpg bleed in Adaptive/Stretch or narrower Aspect Ratio and eliminates white alpha=0 bars).
		updateStageLetterbox(stageW, stageH, boxX, boxY, boxW, boxH);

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
			}

			syncStage3D(st, vpX, vpY, vpW, vpH, currentResFactorX, currentResFactorY);
			syncStarlingWorldOffset(st);
			syncStarlingRenderListener(st);
		} else {
			setAdaptiveFallbackHooks(needExpand);
		}

		syncRunStateVisuals(true);
		updateStateWatch(cachedNeedWatch);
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

	function syncStage3D(st:Starling, vpX:Int, vpY:Int, vpW:Int, vpH:Int, resFactorX:Float, resFactorY:Float):Void {
		var stage3D = st.stage3D;
		if (stage == null || stage.window == null || stage3D == null) {
			return;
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
			return;
		}

		// Keep Stage3D backbuffer independent of renderScale so StarlingHud & UI render at crisp native resolution.
		var dpr = stage.window != null && stage.window.scale > 0 ? stage.window.scale : 1.0;
		var quadW = Math.round(vpW * dpr);
		var quadH = Math.round(vpH * dpr);
		var bbW = Math.round(vpW * dpr * resFactorX);
		var bbH = Math.round(vpH * dpr * resFactorY);

		var maxW = context.maxBackBufferWidth > 0 ? context.maxBackBufferWidth : 4096;
		var maxH = context.maxBackBufferHeight > 0 ? context.maxBackBufferHeight : 4096;
		if (bbW > maxW || bbH > maxH) {
			var clampFactor = Math.min(maxW / bbW, maxH / bbH);
			bbW = Math.floor(bbW * clampFactor);
			bbH = Math.floor(bbH * clampFactor);
		}
		if (bbW < 64) bbW = 64;
		if (bbH < 64) bbH = 64;

		var needsQuadScale = (bbW != quadW || bbH != quadH);
		var backbufferChanged = (context.backBufferWidth != bbW || context.backBufferHeight != bbH);
		var quadChanged = needsQuadScale && (lastQuadW != quadW || lastQuadH != quadH);
		var quadCleared = !needsQuadScale && customQuadActive;

		if (backbufferChanged || quadChanged || quadCleared) {
			try {
				context.configureBackBuffer(bbW, bbH, st.antiAliasing, true, false);
				if (needsQuadScale || quadCleared) {
					// OpenFL configureBackBuffer skips re-uploading __vertexBuffer when bbW/bbH match the previous
					// backbuffer size (e.g., Fullscreen 32:9 Stretch -> Adaptive at 1920x540), so reset it explicitly.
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

	inline function isWorldScaleActive():Bool {
		return Math.abs(currentRenderScale - 1.0) > 0.001;
	}

	inline function computeWorldFilterResolution():Float {
		var resRef = currentDisplayMode == "fullscreen" ? Math.max(currentResFactorX, currentResFactorY) : 1.0;
		return Math.max(0.05, Math.min(4.0, currentRenderScale * resRef));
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
		if (!isWorldScaleActive()) {
			detachPainterSyncHook();
		}
		var wantListener = (customWorld != null || isWorldScaleActive()) && st != null;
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
		cachedCtx3D = null;
		cachedCtxState = null;
	}

	function makeWrappedBatchComplete(painter:Painter, orig:Dynamic):Dynamic {
		return function(batch:Dynamic):Void {
			ensureContextRenderTargetSync(painter);
			orig(batch);
		};
	}

	function ensureContextRenderTargetSync(painter:Painter):Void {
		var state = painter.state;
		if (state == null) {
			return;
		}
		var rtt = state.renderTarget;
		if (rtt == null) {
			return;
		}
		var ctx3d = painter.context;
		if (ctx3d == null) {
			return;
		}
		if (cachedCtx3D != ctx3d) {
			cachedCtx3D = ctx3d;
			cachedCtxState = Reflect.field(ctx3d, "__contextState");
		}
		if (cachedCtxState == null) {
			return;
		}
		var rttBase = rtt.base;
		if (rttBase == null) {
			return;
		}
		// OpenFL RectangleTexture.__getGLFramebuffer binds GL to the new texture without clearing
		// __contextState.renderToTexture, so flushing the prior RTT batch skips gl.bindFramebuffer.
		if (Reflect.field(cachedCtxState, "renderToTexture") == rttBase) {
			var curFbo:Dynamic = Reflect.field(cachedCtxState, "__currentGLFramebuffer");
			var targetFbo:Dynamic = Reflect.field(rttBase, "__glFramebuffer");
			if (curFbo != targetFbo) {
				Reflect.setField(cachedCtxState, "renderToTexture", null);
			}
		}
	}

	function detachStarlingRenderListener():Void {
		if (renderListenerStarling != null) {
			renderListenerStarling.removeEventListener("render", onStarlingPreRender);
			renderListenerStarling = null;
		}
	}

	function onStarlingPreRender(_:StarlingEvent):Void {
		var st = renderListenerStarling != null ? renderListenerStarling : getStarling();
		if (st == null || st.root == null) {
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
				|| Math.abs(worldFilter.resolution - cachedWorldFilterRes) > 0.001)) {
				syncStarlingWorldOffset(st);
			}
		} else if (cachedWorld != null && isWorldScaleActive()) {
			if (cachedWorld.filter == null || Math.abs(cachedWorld.filter.resolution - cachedWorldFilterRes) > 0.001) {
				syncStarlingWorldOffset(st);
			}
		}
	}

	function clearWorldFilter(target:StarlingDisplayObject):Void {
		if (!isWorldScaleActive()) {
			detachPainterSyncHook();
		}
		if (worldFilter != null) {
			if (target != null && target.filter == worldFilter) {
				target.filter = null;
			}
			worldFilter.dispose();
			worldFilter = null;
		}
	}

	function applyWorldFilter(st:Starling, target:StarlingDisplayObject):Void {
		ensurePainterSyncHook(st);
		if (target == null) {
			return;
		}
		var filterRes = cachedWorldFilterRes;
		if (target.filter == null) {
			if (worldFilter == null) {
				if (st.stage3D == null) {
					return;
				}
				st.makeCurrent();
				worldFilter = new FragmentFilter();
				worldFilter.alwaysDrawToBackBuffer = true;
			}
			if (Math.abs(worldFilter.resolution - filterRes) > 0.001) {
				worldFilter.resolution = filterRes;
			}
			target.filter = worldFilter;
		} else if (target.filter == worldFilter) {
			if (Math.abs(worldFilter.resolution - filterRes) > 0.001) {
				worldFilter.resolution = filterRes;
			}
		} else {
			// Preserve game's own world filter (e.g., saturateWorld ColorMatrixFilter) while applying Render Scale.
			if (Math.abs(target.filter.resolution - filterRes) > 0.001) {
				target.filter.resolution = filterRes;
			}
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
		clearWorldFilter(customWorld);
		if (customWorld == null) {
			return;
		}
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
		if (!cachedWorldResolved && facade != null && facade.starlingLayerManager != null) {
			cachedWorldResolved = true;
			var wObj:Dynamic = Reflect.field(facade.starlingLayerManager, "mWorld");
			if (wObj != null && Std.isOfType(wObj, StarlingDisplayObject)) {
				cachedWorld = cast wObj;
			}
		}

		var wantScale = isWorldScaleActive();

		if (cachedWorld != null && cachedWorld.stage != null) {
			unwrapCustomWorld(st);
			// Newer build with StarlingWorld wrapper
			if (cachedWorld.x != targetWorldOffX) cachedWorld.x = targetWorldOffX;
			if (cachedWorld.y != targetWorldOffY) cachedWorld.y = targetWorldOffY;
			if (st.root.x != 0) st.root.x = 0;
			if (st.root.y != 0) st.root.y = 0;

			if (wantScale) {
				applyWorldFilter(st, cachedWorld);
			} else {
				clearWorldFilter(cachedWorld);
				if (cachedWorld.filter != null && cachedWorld.filter.resolution != 1.0) {
					cachedWorld.filter.resolution = 1.0;
				}
			}
			syncStarlingRenderListener(st);
			return;
		}

		var rootContainer = Std.downcast(st.root, StarlingContainer);
		if (rootContainer == null) {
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
				if (layer.x != 0) layer.x = 0;
				if (layer.y != 0) layer.y = 0;
			}
			applyWorldFilter(st, wrapper);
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
			if (layer.x != invX) layer.x = invX;
			if (layer.y != invY) layer.y = invY;
		}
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
		// reveal expanded dungeon world edge-to-edge (hide letterbox + Town side wings).
		// Outside RunState (Town/Menus): keep OutOufBoundLetterbox visible (clips off-stage FriendsBar etc.) and show side wings.
		var expandRun = (inRun == 1 && currentNeedExpand);
		if (cachedLetterbox != null) {
			var wantLb = !expandRun;
			if (cachedLetterbox.visible != wantLb) {
				cachedLetterbox.visible = wantLb;
			}
		}
		var wantSideArt = !expandRun;
		for (art in sideArtObjects) {
			if (art.visible != wantSideArt) {
				art.visible = wantSideArt;
			}
		}

		// Ensure opaque Starling background clear alpha=0xFF so empty canvas regions never turn transparent/white.
		var st = getStarling();
		if (st != null && st.stage != null) {
			var wantColor:UInt = inRun == 1 ? 0xFF000000 : 0xFF1E0808;
			if (st.stage.color != wantColor) {
				st.stage.color = wantColor;
			}
		}

		// Expand TileGrid visibility strictly in RunState when FOV expands beyond 1920x1080.
		if (expandRun) {
			attachTileExpandTask();
		} else {
			clearExtraTiles();
			detachTileExpandTask();
		}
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
		var st = getStarling();
		if (st != null) {
			if (!overlayDetached) {
				ensureOverlayIsolation(st, facade.scalingRoot);
				if (overlayDetached) {
					setAdaptiveFallbackHooks(false);
				}
			}
			// When render-scale listener is attached with an active world wrapper, onStarlingPreRender
			// verifies/repairs the wrapper & filter right before Starling renders (avoids double work per frame).
			if (renderListenerStarling != st || (customWorld == null && cachedWorld == null)) {
				var root = st.root;
				if (root != null) {
					var needSync = !cachedWorldResolved;
					if (!needSync && cachedWorld != null && cachedWorld.stage != null) {
						needSync = cachedWorld.x != targetWorldOffX || cachedWorld.y != targetWorldOffY;
					} else if (!needSync) {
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
				if (pendingBackBufferRefresh == 0 && !cachedNeedWatch) {
					updateStateWatch(false);
				}
			}
		}
		syncRunStateVisuals(false);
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

	inline function resetTileCache():Void {
		cachedFloor = null;
		cachedTileGrid = null;
		cachedTilesVec = null;
		cachedRawTileCount = -1;
		nonNullTiles.resize(0);
		lastTileVrX = Math.NaN;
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
			cachedFloor = floor;
			cachedTileGrid = tg;
			cachedTilesVec = Reflect.field(tg, "mTiles");
			cachedRawTileCount = -1;
			lastTileVrX = Math.NaN;
		}
		var tiles:openfl.Vector<Tile> = cast cachedTilesVec;
		if (tiles == null) {
			return;
		}
		var rawLen = tiles.length;
		if (rawLen != cachedRawTileCount) {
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

		nextExtraTiles.resize(0);
		for (t in nonNullTiles) {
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

		// Remove only previous extra tiles that have left expandedBounds and are outside vanilla vr
		for (prev in extraVisibleTiles) {
			if (prev != null && prev.isOnStage) {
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
			if (t != null && t.isOnStage && (vr == null || t.bounds == null || !t.bounds.intersects(vr))) {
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

	public function destroy():Void {
		setAdaptiveFallbackHooks(false);
		detachContextListener();
		detachStarlingRenderListener();
		clearExtraTiles();
		detachTileExpandTask();
		if (stateWatchTask != null) {
			stateWatchTask.destroy();
			stateWatchTask = null;
		}
		restoreOverlayIsolation();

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

		if (st != null && st.stage != null) {
			st.stage.stageWidth = 1920;
			st.stage.stageHeight = 1080;
			st.stage.color = 0;
		}
		if (stage != null) {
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
							st.stage3D.context3D.configureBackBuffer(rw, rh, st.antiAliasing, true, false);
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

		cachedStarling = null;
		cachedStage3D = null;
		facade = null;
		stage = null;
		settings = null;
	}
}
