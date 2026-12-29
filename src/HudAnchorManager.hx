package mods.display_tweaks;

import brain.sceneGraph.SceneGraphManager;
import facade.DBFacade;
import openfl.Vector;
import openfl.display.DisplayObject as FlashDisplayObject;
import openfl.display.DisplayObjectContainer as FlashContainer;
import openfl.geom.Rectangle;
import openfl.geom.Vector3D;
import starling.display.DisplayObject as StarlingDisplayObject;
import starling.display.DisplayObjectContainer as StarlingContainer;
import uI.hud.UIHud;
import uI.hud.starlingConverted.StarlingBuff;
import uI.hud.starlingConverted.StarlingChatPrompt;
import uI.hud.starlingConverted.StarlingHud;
import uI.hud.starlingConverted.StarlingOffScreenManager;

private typedef StarlingChildAnchor = {
	var node:StarlingDisplayObject;
	var baseX:Float;
	var baseY:Float;
	var baseScaleX:Float;
	var baseScaleY:Float;
	var pivotX:Float;
	var pivotY:Float;
	var dirX:Int;
	var dirY:Int;
	var useDockScale:Bool;
	var isProfile:Bool;
	var isXpRoot:Bool;
}

private typedef FlashChildAnchor = {
	var node:FlashDisplayObject;
	var baseX:Float;
	var baseY:Float;
	var baseScaleX:Float;
	var baseScaleY:Float;
	var pivotX:Float;
	var pivotY:Float;
	var dirX:Int;
	var dirY:Int;
	var useDockScale:Bool;
	var isProfile:Bool;
	var isXpRoot:Bool;
}

private typedef DestAnchor = {
	var baseX:Float;
	var baseY:Float;
	var pivotX:Float;
	var pivotY:Float;
	var dirX:Int;
	var dirY:Int;
	var useDockScale:Bool;
}

/**
 * Scales and anchors Dungeon HUD elements cleanly across both Original (`mHudType == 0`)
 * and Condensed (`mHudType == 1`) HUD layouts:
 *  - Vertical edge anchoring on taller-than-16:9 Extended View aspect ratios.
 *  - Configurable horizontal edge anchoring / safe-zone on ultrawide Extended View.
 *  - Uniform in-dungeon HUD scaling (75% - 125%) preserving StarlingInput, tooltips,
 *    world cutout masking, and pickup bulge animations.
 */
class HudAnchorManager {
	static inline final MID_X:Float = 960.0;
	static inline final DEADZONE_X:Float = 320.0;
	static inline final MID_Y:Float = 540.0;
	static inline final DEADZONE_Y:Float = 80.0;
	static inline final DESIGN_W:Float = 1920.0;
	static inline final DESIGN_H:Float = 1080.0;

	var lastAppliedFullLeftX:Float = 0.0;
	var lastAppliedFullRightX:Float = 0.0;
	var lastAppliedLeftX:Float = 0.0;
	var lastAppliedRightX:Float = 0.0;
	var lastAppliedTopY:Float = 0.0;
	var lastAppliedBottomY:Float = 0.0;
	var lastAppliedScale:Float = 1.0;
	var tmpRect:Rectangle = new Rectangle();

	// StarlingHud tracking state
	var trackedStarlingHud:Null<StarlingHud>;
	var trackedViewRoot:Null<StarlingContainer>;
	var trackedHudType:Int = -1;
	var starlingChildMap:Map<StarlingDisplayObject, StarlingChildAnchor> = new Map();
	var starlingChildren:Array<StarlingChildAnchor> = [];
	var offScreenSet:Map<StarlingDisplayObject, Bool> = new Map();

	var baseProfileRest:Float = 1.0;
	var hasProfileRest:Bool = false;
	var baseXpRest:Float = 1.0;
	var hasXpRest:Bool = false;

	var trackedStacksRoot:Null<StarlingDisplayObject>;
	var baseStacksX:Float = 0.0;
	var baseStacksY:Float = 0.0;
	var baseStacksScaleX:Float = 1.0;
	var baseStacksScaleY:Float = 1.0;

	var trackedOptionsRoot:Null<StarlingDisplayObject>;
	var baseOptionsX:Float = 0.0;
	var baseOptionsY:Float = 0.0;
	var baseOptionsScaleX:Float = 0.9;
	var baseOptionsScaleY:Float = 0.9;

	var trackedChatPrompt:Null<StarlingChatPrompt>;
	var chatPromptBaked:Bool = false;
	var chatLabelBaked:Bool = false;
	var baseChatBarX:Float = 0.0;
	var baseChatBarY:Float = 0.0;
	var baseChatBarScaleX:Float = 1.0;
	var baseChatBarScaleY:Float = 1.0;
	var baseChatLabelX:Float = 0.0;
	var baseChatLabelY:Float = 0.0;
	var baseChatLabelScaleX:Float = 1.0;
	var baseChatLabelScaleY:Float = 1.0;
	var appliedChatScale:Float = 1.0;
	var appliedChatOffY:Float = 0.0;

	var trackedChatHolder:Null<FlashDisplayObject>;
	var baseChatHolderX:Float = 0.0;
	var baseChatHolderY:Float = 0.0;
	var baseChatHolderScaleX:Float = 1.0;
	var baseChatHolderScaleY:Float = 1.0;

	var trackedDestinations:Null<Vector<Vector3D>>;
	var destAnchors:Array<DestAnchor> = [];

	// Flash UIHud fallback tracking state
	var trackedFlashHud:Null<UIHud>;
	var trackedFlashRoot:Null<FlashContainer>;
	var trackedFlashHudType:Int = -1;
	var flashChildMap:Map<FlashDisplayObject, FlashChildAnchor> = new Map();
	var flashChildren:Array<FlashChildAnchor> = [];
	var baseFlashProfileRest:Float = 1.0;
	var hasFlashProfileRest:Bool = false;
	var baseFlashXpRest:Float = 1.0;
	var hasFlashXpRest:Bool = false;

	var trackedFlashOptions:Null<FlashDisplayObject>;
	var baseFlashOptionsX:Float = 0.0;
	var baseFlashOptionsY:Float = 0.0;
	var baseFlashOptionsScaleX:Float = 0.9;
	var baseFlashOptionsScaleY:Float = 0.9;

	var trackedFlashStacks:Null<FlashDisplayObject>;
	var baseFlashStacksX:Float = 0.0;
	var baseFlashStacksY:Float = 0.0;
	var baseFlashStacksScaleX:Float = 1.0;
	var baseFlashStacksScaleY:Float = 1.0;

	var flashDestCaptured:Bool = false;
	var flashBaseDests:Array<Vector3D> = [];
	var flashAppliedDests:Array<Null<Vector3D>> = [];
	var flashDestMeta:Array<DestAnchor> = [];

	// Non-HUD dungeon overlays (scalingRoot root fields, layer 105 popups, layer 50 alerts).
	var trackedFacade:Null<DBFacade> = null;
	var trackedSessionId:Null<FlashDisplayObject> = null;
	var trackedFpsField:Null<FlashDisplayObject> = null;
	var trackedReconnectField:Null<FlashDisplayObject> = null;
	var trackedRevivePanel:Null<FlashContainer> = null;
	var baseReviveX:Float = 0.0;
	var baseReviveY:Float = 0.0;
	var trackedReviveKing:Null<FlashDisplayObject> = null;
	var baseKingX:Float = 0.0;
	var baseKingY:Float = 0.0;
	var hasBaseKing:Bool = false;
	var trackedHitTab:Null<FlashContainer> = null;
	var hitTabBaseX:Float = 20.0;
	var hitTabBaseY:Float = 250.0;
	var lastHitTabOffX:Float = Math.NaN;
	var lastHitTabOffY:Float = Math.NaN;
	var newsFeedMap:Map<FlashContainer, { node:FlashContainer, appliedOffX:Float, appliedOffY:Float, stamp:Int }> = new Map();
	var newsFeedList:Array<{ node:FlashContainer, appliedOffX:Float, appliedOffY:Float, stamp:Int }> = [];
	var overlayScanGen:Int = 0;
	var overlaysAnchored:Bool = false;

	public function new() {}

	public inline function isAnchored():Bool {
		return Math.abs(lastAppliedFullLeftX) > 0.01
			|| Math.abs(lastAppliedFullRightX) > 0.01
			|| Math.abs(lastAppliedLeftX) > 0.01
			|| Math.abs(lastAppliedRightX) > 0.01
			|| Math.abs(lastAppliedTopY) > 0.01
			|| Math.abs(lastAppliedBottomY) > 0.01
			|| Math.abs(lastAppliedScale - 1.0) > 0.001
			|| overlaysAnchored;
	}

	static inline function shiftXFor(dirX:Int, shiftLeftX:Float, shiftRightX:Float):Float {
		return dirX < 0 ? shiftLeftX : (dirX > 0 ? shiftRightX : 0.0);
	}

	static inline function shiftYFor(dirY:Int, shiftTopY:Float, shiftBottomY:Float):Float {
		return dirY < 0 ? shiftTopY : (dirY > 0 ? shiftBottomY : 0.0);
	}

	static inline function classifyCenterX(centerX:Float):Int {
		if (centerX < MID_X - DEADZONE_X) {
			return -1;
		}
		if (centerX > MID_X + DEADZONE_X) {
			return 1;
		}
		return 0;
	}

	static inline function classifyCenterY(centerY:Float):Int {
		if (centerY < MID_Y - DEADZONE_Y) {
			return -1;
		}
		if (centerY > MID_Y + DEADZONE_Y) {
			return 1;
		}
		return 0;
	}

	static inline function resolvePivotX(dirX:Int):Float {
		return dirX < 0 ? 0.0 : (dirX > 0 ? DESIGN_W : MID_X);
	}

	static inline function resolvePivotY(dirY:Int):Float {
		return dirY < 0 ? 0.0 : DESIGN_H;
	}

	static inline function computeDockScale(hudScale:Float, starW:Int):Float {
		var maxDockScale = Math.max(1.0, starW / DESIGN_W);
		return Math.min(hudScale, maxDockScale);
	}

	static inline function computeDestAnchor(px:Float, py:Float, hudType:Int):DestAnchor {
		var dirY = py < MID_Y ? -1 : 1;
		if (hudType == 1 && dirY > 0) {
			return {
				baseX: px,
				baseY: py,
				pivotX: MID_X,
				pivotY: DESIGN_H,
				dirX: 0,
				dirY: 1,
				useDockScale: true
			};
		}
		var dirX = classifyCenterX(px);
		return {
			baseX: px,
			baseY: py,
			pivotX: resolvePivotX(dirX),
			pivotY: resolvePivotY(dirY),
			dirX: dirX,
			dirY: dirY,
			useDockScale: false
		};
	}

	public function sync(facade:Null<DBFacade>, inRun:Int, expandActive:Bool, worldOffX:Float, worldOffY:Float,
			starW:Int, hudScale:Float, spreadRatio:Float,
			safeLeft:Float = 0.0, safeTop:Float = 0.0, safeRight:Float = 0.0, safeBottom:Float = 0.0):Void {
		var offY = (inRun == 1 && expandActive && worldOffY > 0.5) ? worldOffY : 0.0;
		var fullOffX = (inRun == 1 && expandActive && worldOffX > 0.5) ? worldOffX : 0.0;
		var clampedSpread = Math.max(0.0, Math.min(1.0, spreadRatio));
		var anchorOffX = fullOffX * clampedSpread;
		var sL = inRun == 1 ? Math.max(0.0, safeLeft) : 0.0;
		var sT = inRun == 1 ? Math.max(0.0, safeTop) : 0.0;
		var sR = inRun == 1 ? Math.max(0.0, safeRight) : 0.0;
		var sB = inRun == 1 ? Math.max(0.0, safeBottom) : 0.0;
		var fullLeftX = -fullOffX + sL;
		var fullRightX = fullOffX - sR;
		var shiftLeftX = Math.max(-anchorOffX, fullLeftX);
		var shiftRightX = Math.min(anchorOffX, fullRightX);
		var shiftTopY = -offY + sT;
		var shiftBottomY = offY - sB;
		var scale = inRun == 1 ? Math.max(0.75, Math.min(1.25, hudScale)) : 1.0;

		if (facade == null) {
			if (isAnchored()) {
				restore();
			}
			return;
		}
		trackedFacade = facade;
		var hasShift = Math.abs(fullLeftX) > 0.0 || Math.abs(fullRightX) > 0.0
			|| Math.abs(shiftLeftX) > 0.0 || Math.abs(shiftRightX) > 0.0
			|| Math.abs(shiftTopY) > 0.0 || Math.abs(shiftBottomY) > 0.0;
		if (!hasShift && Math.abs(scale - 1.0) <= 0.001 && !isAnchored()) {
			return;
		}

		if (hasShift) {
			syncDungeonOverlays(facade, fullLeftX, fullRightX, shiftLeftX, shiftRightX, shiftTopY, shiftBottomY);
		} else if (overlaysAnchored) {
			resetDungeonOverlays(facade);
		}

		if (facade.hud == null) {
			if (trackedStarlingHud != null) {
				resetStarlingState();
			}
			if (trackedFlashHud != null) {
				resetFlashState();
			}
			lastAppliedFullLeftX = fullLeftX;
			lastAppliedFullRightX = fullRightX;
			lastAppliedLeftX = shiftLeftX;
			lastAppliedRightX = shiftRightX;
			lastAppliedTopY = shiftTopY;
			lastAppliedBottomY = shiftBottomY;
			lastAppliedScale = (inRun == 1) ? scale : 1.0;
			return;
		}

		var sHud = Std.downcast(facade.hud, StarlingHud);
		if (sHud != null) {
			if (trackedFlashHud != null) {
				resetFlashState();
			}
			syncStarlingHud(sHud, fullLeftX, fullRightX, shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, starW, scale);
			lastAppliedFullLeftX = fullLeftX;
			lastAppliedFullRightX = fullRightX;
			lastAppliedLeftX = shiftLeftX;
			lastAppliedRightX = shiftRightX;
			lastAppliedTopY = shiftTopY;
			lastAppliedBottomY = shiftBottomY;
			lastAppliedScale = scale;
			return;
		}

		var uHud = Std.downcast(facade.hud, UIHud);
		if (uHud != null) {
			if (trackedStarlingHud != null) {
				resetStarlingState();
			}
			syncFlashHud(uHud, fullLeftX, fullRightX, shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, starW, scale);
			lastAppliedFullLeftX = fullLeftX;
			lastAppliedFullRightX = fullRightX;
			lastAppliedLeftX = shiftLeftX;
			lastAppliedRightX = shiftRightX;
			lastAppliedTopY = shiftTopY;
			lastAppliedBottomY = shiftBottomY;
			lastAppliedScale = scale;
		}
	}

	public function restore():Void {
		resetDungeonOverlays(trackedFacade);
		if (trackedStarlingHud != null) {
			syncStarlingHud(trackedStarlingHud, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Std.int(DESIGN_W), 1.0);
		}
		if (trackedFlashHud != null) {
			syncFlashHud(trackedFlashHud, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, Std.int(DESIGN_W), 1.0);
		}
		lastAppliedFullLeftX = 0.0;
		lastAppliedFullRightX = 0.0;
		lastAppliedLeftX = 0.0;
		lastAppliedRightX = 0.0;
		lastAppliedTopY = 0.0;
		lastAppliedBottomY = 0.0;
		lastAppliedScale = 1.0;
	}

	function syncStarlingHud(sHud:StarlingHud, fullLeftX:Float, fullRightX:Float,
			shiftLeftX:Float, shiftRightX:Float, shiftTopY:Float, shiftBottomY:Float,
			starW:Int, scale:Float):Void {
		var view = @:privateAccess sHud.mView;
		var viewRoot = view != null ? Std.downcast(view.root, StarlingContainer) : null;
		var hudType:Int = @:privateAccess sHud.mHudType;

		if (trackedStarlingHud != sHud) {
			resetStarlingState();
			trackedStarlingHud = sHud;
			trackedViewRoot = viewRoot;
			trackedHudType = hudType;
		} else if (trackedViewRoot != viewRoot || trackedHudType != hudType) {
			// Same HUD instance rebuilt its layout (e.g. Original <-> Condensed switch);
			// clear cached baselines without clobbering freshly-built mProfileRest/mXpRest/mBuffViews.
			clearStarlingTracking();
			trackedStarlingHud = sHud;
			trackedViewRoot = viewRoot;
			trackedHudType = hudType;
		}

		var dockScale = computeDockScale(scale, starW);
		var dirty = false;

		// Exclude active off-screen indicator clips from static HUD anchoring.
		offScreenSet.clear();
		var offScreen:Null<StarlingOffScreenManager> = @:privateAccess sHud.mOffScreen;
		if (offScreen != null) {
			var clips = @:privateAccess offScreen.mClips;
			if (clips != null) {
				for (clip in clips) {
					if (clip != null && clip.root != null) {
						offScreenSet.set(clip.root, true);
					}
				}
			}
			var boundsRect = @:privateAccess offScreen.mBounds;
			if (boundsRect != null) {
				var bx = 50.0 + fullLeftX;
				var by = 100.0 + shiftTopY;
				var bw = (DESIGN_W - 110.0) + (fullRightX - fullLeftX);
				var bh = (DESIGN_H - 225.0) + (shiftBottomY - shiftTopY);
				if (Math.abs(boundsRect.x - bx) > 0.1 || Math.abs(boundsRect.y - by) > 0.1
					|| Math.abs(boundsRect.width - bw) > 0.1 || Math.abs(boundsRect.height - bh) > 0.1) {
					boundsRect.setTo(bx, by, bw, bh);
				}
			}
		}

		var teamLoot = @:privateAccess sHud.mTeamLoot;
		var teamLootRoot:Null<StarlingDisplayObject> = teamLoot != null ? teamLoot.root : null;
		var profileNode:Null<StarlingDisplayObject> = @:privateAccess sHud.mProfile;
		var xpNode:Null<StarlingDisplayObject> = @:privateAccess sHud.mXpRoot;
		var profileBulging:Bool = @:privateAccess sHud.mProfileBulging;
		var xpBulging:Bool = @:privateAccess sHud.mXpBulging;

		if (viewRoot != null) {
			var i = 0;
			while (i < viewRoot.numChildren) {
				var ch = viewRoot.getChildAt(i);
				if (ch != null && ch != teamLootRoot && !offScreenSet.exists(ch)) {
					var entry = starlingChildMap.get(ch);
					if (entry == null) {
						var dirX = 0;
						var dirY = 0;
						var pivotX = MID_X;
						var pivotY = DESIGN_H;
						var useDockScale = false;
						if (ch.name != "UI_center_message") {
							ch.getBounds(viewRoot, tmpRect);
							var hasRect = tmpRect != null && tmpRect.width > 0.0 && tmpRect.height > 0.0;
							var centerX = hasRect ? (tmpRect.x + tmpRect.width * 0.5) : ch.x;
							var centerY = hasRect ? (tmpRect.y + tmpRect.height * 0.5) : ch.y;
							dirY = classifyCenterY(centerY);
							if (dirY != 0) {
								if (hudType == 1 && dirY > 0) {
									// Condensed HUD bottom elements share a seamless 1920px dock anchored at bottom-center.
									dirX = 0;
									pivotX = MID_X;
									pivotY = DESIGN_H;
									useDockScale = true;
								} else {
									dirX = classifyCenterX(centerX);
									pivotX = resolvePivotX(dirX);
									pivotY = resolvePivotY(dirY);
								}
							}
						}
						var isProf = (ch == profileNode);
						var isXp = (ch == xpNode);
						var bScaleX = ch.scaleX;
						var bScaleY = ch.scaleY;
						if (isProf) {
							var pRest:Float = @:privateAccess sHud.mProfileRest;
							if (!hasProfileRest) {
								baseProfileRest = (!Math.isNaN(pRest) && pRest > 0.0) ? pRest : bScaleX;
								hasProfileRest = true;
							}
							bScaleX = baseProfileRest;
							bScaleY = baseProfileRest;
						} else if (isXp) {
							var xRest:Float = @:privateAccess sHud.mXpRest;
							if (!hasXpRest) {
								baseXpRest = (!Math.isNaN(xRest) && xRest > 0.0) ? xRest : bScaleX;
								hasXpRest = true;
							}
							bScaleX = baseXpRest;
							bScaleY = baseXpRest;
						}
						entry = {
							node: ch,
							baseX: ch.x,
							baseY: ch.y,
							baseScaleX: bScaleX,
							baseScaleY: bScaleY,
							pivotX: pivotX,
							pivotY: pivotY,
							dirX: dirX,
							dirY: dirY,
							useDockScale: useDockScale,
							isProfile: isProf,
							isXpRoot: isXp
						};
						starlingChildMap.set(ch, entry);
						starlingChildren.push(entry);
					}
					if (entry.dirY != 0) {
						var s = entry.useDockScale ? dockScale : scale;
						var targetX = entry.pivotX + shiftXFor(entry.dirX, shiftLeftX, shiftRightX) + (entry.baseX - entry.pivotX) * s;
						var targetY = entry.pivotY + shiftYFor(entry.dirY, shiftTopY, shiftBottomY) + (entry.baseY - entry.pivotY) * s;
						if (Math.abs(ch.x - targetX) > 0.01) {
							ch.x = targetX;
							dirty = true;
						}
						if (Math.abs(ch.y - targetY) > 0.01) {
							ch.y = targetY;
							dirty = true;
						}
						if (entry.isProfile) {
							@:privateAccess sHud.mProfileRest = baseProfileRest * s;
						} else if (entry.isXpRoot) {
							@:privateAccess sHud.mXpRest = baseXpRest * s;
						}
						var skipScale = (entry.isProfile && profileBulging) || (entry.isXpRoot && xpBulging);
						if (!skipScale) {
							var targetSX = entry.baseScaleX * s;
							var targetSY = entry.baseScaleY * s;
							if (Math.abs(ch.scaleX - targetSX) > 0.001 || Math.abs(ch.scaleY - targetSY) > 0.001) {
								ch.scaleX = targetSX;
								ch.scaleY = targetSY;
								dirty = true;
							}
						}
					}
				}
				i++;
			}
		}

		// Stacks HUD: Top-Left corner anchor
		var stacks = @:privateAccess sHud.mStacks;
		if (stacks != null && stacks.root != null) {
			if (trackedStacksRoot != stacks.root) {
				trackedStacksRoot = stacks.root;
				baseStacksX = stacks.root.x;
				baseStacksY = stacks.root.y;
				baseStacksScaleX = stacks.root.scaleX;
				baseStacksScaleY = stacks.root.scaleY;
			}
			var targetStacksX = shiftLeftX + baseStacksX * scale;
			var targetStacksY = shiftTopY + baseStacksY * scale;
			var targetStacksSX = baseStacksScaleX * scale;
			var targetStacksSY = baseStacksScaleY * scale;
			if (Math.abs(stacks.root.x - targetStacksX) > 0.01) {
				stacks.root.x = targetStacksX;
				dirty = true;
			}
			if (Math.abs(stacks.root.y - targetStacksY) > 0.01) {
				stacks.root.y = targetStacksY;
				dirty = true;
			}
			if (Math.abs(stacks.root.scaleX - targetStacksSX) > 0.001 || Math.abs(stacks.root.scaleY - targetStacksSY) > 0.001) {
				stacks.root.scaleX = targetStacksSX;
				stacks.root.scaleY = targetStacksSY;
				dirty = true;
			}
		}

		// Options gear button: Top-Right corner anchor
		var opts = @:privateAccess sHud.mOptionsView;
		if (opts != null && opts.root != null) {
			if (trackedOptionsRoot != opts.root) {
				trackedOptionsRoot = opts.root;
				baseOptionsX = opts.root.x;
				baseOptionsY = opts.root.y;
				baseOptionsScaleX = opts.root.scaleX;
				baseOptionsScaleY = opts.root.scaleY;
			}
			var targetOptsX = DESIGN_W + shiftRightX + (baseOptionsX - DESIGN_W) * scale;
			var targetOptsY = shiftTopY + baseOptionsY * scale;
			var targetOptsSX = baseOptionsScaleX * scale;
			var targetOptsSY = baseOptionsScaleY * scale;
			if (Math.abs(opts.root.x - targetOptsX) > 0.01) {
				opts.root.x = targetOptsX;
				dirty = true;
			}
			if (Math.abs(opts.root.y - targetOptsY) > 0.01) {
				opts.root.y = targetOptsY;
				dirty = true;
			}
			if (Math.abs(opts.root.scaleX - targetOptsSX) > 0.001 || Math.abs(opts.root.scaleY - targetOptsSY) > 0.001) {
				opts.root.scaleX = targetOptsSX;
				opts.root.scaleY = targetOptsSY;
				dirty = true;
			}
		}

		// Active buff icons
		var buffs:Null<Vector<StarlingBuff>> = @:privateAccess sHud.mBuffViews;
		if (buffs != null) {
			var buffIdx = 0;
			var buffScale = hudType == 1 ? dockScale : scale;
			var buffPivotX = hudType == 1 ? MID_X : 0.0;
			var buffDirX = hudType == 1 ? 0 : -1;
			var buffXOffset = hudType == 1 ? 455.0 : 424.0;
			var baseBuffY = hudType == 1 ? 865.0 : 980.0;
			for (bv in buffs) {
				if (bv != null && bv.root != null) {
					var baseBuffX = buffXOffset + 63.0 * buffIdx;
					var targetBX = buffPivotX + shiftXFor(buffDirX, shiftLeftX, shiftRightX) + (baseBuffX - buffPivotX) * buffScale;
					var targetBY = DESIGN_H + shiftBottomY + (baseBuffY - DESIGN_H) * buffScale;
					if (Math.abs(bv.root.x - targetBX) > 0.01 || Math.abs(bv.root.y - targetBY) > 0.01) {
						bv.root.x = targetBX;
						bv.root.y = targetBY;
						dirty = true;
					}
					if (Math.abs(bv.root.scaleX - buffScale) > 0.001 || Math.abs(bv.root.scaleY - buffScale) > 0.001) {
						bv.root.scaleX = buffScale;
						bv.root.scaleY = buffScale;
						dirty = true;
					}
				}
				buffIdx++;
			}
		}

		// Chat prompt (Starling) + Flash chat holder: Bottom-Center dock anchor
		var chatScale = hudType == 1 ? dockScale : scale;
		var prompt = @:privateAccess sHud.mChatPrompt;
		if (prompt != null) {
			var bar = @:privateAccess prompt.mBar;
			var lbl = @:privateAccess prompt.mLabel;
			var nowBarBaked = @:privateAccess prompt.mView != null;
			var nowLabelBaked = @:privateAccess prompt.mLabelArt != null;
			if (trackedChatPrompt != prompt) {
				trackedChatPrompt = prompt;
				baseChatBarX = bar != null ? bar.x : 0.0;
				baseChatBarY = bar != null ? bar.y : 0.0;
				baseChatBarScaleX = bar != null ? bar.scaleX : 1.0;
				baseChatBarScaleY = bar != null ? bar.scaleY : 1.0;
				baseChatLabelX = lbl != null ? lbl.x : 0.0;
				baseChatLabelY = lbl != null ? lbl.y : 0.0;
				baseChatLabelScaleX = lbl != null ? lbl.scaleX : 1.0;
				baseChatLabelScaleY = lbl != null ? lbl.scaleY : 1.0;
				appliedChatScale = 1.0;
				appliedChatOffY = 0.0;
				chatPromptBaked = nowBarBaked;
				chatLabelBaked = nowLabelBaked;
			} else {
				var prevS = appliedChatScale > 0.0 ? appliedChatScale : 1.0;
				if (!chatPromptBaked && nowBarBaked && bar != null) {
					chatPromptBaked = true;
					baseChatBarX = MID_X + (bar.x - MID_X) / prevS;
					baseChatBarY = DESIGN_H + (bar.y - DESIGN_H - appliedChatOffY) / prevS;
				}
				if (!chatLabelBaked && nowLabelBaked && lbl != null) {
					chatLabelBaked = true;
					baseChatLabelX = MID_X + (lbl.x - MID_X) / prevS;
					baseChatLabelY = DESIGN_H + (lbl.y - DESIGN_H - appliedChatOffY) / prevS;
				}
			}
			if (bar != null) {
				var targetBarX = MID_X + (baseChatBarX - MID_X) * chatScale;
				var targetBarY = DESIGN_H + shiftBottomY + (baseChatBarY - DESIGN_H) * chatScale;
				var targetBarSX = baseChatBarScaleX * chatScale;
				var targetBarSY = baseChatBarScaleY * chatScale;
				if (Math.abs(bar.x - targetBarX) > 0.01 || Math.abs(bar.y - targetBarY) > 0.01) {
					bar.x = targetBarX;
					bar.y = targetBarY;
					dirty = true;
				}
				if (Math.abs(bar.scaleX - targetBarSX) > 0.001 || Math.abs(bar.scaleY - targetBarSY) > 0.001) {
					bar.scaleX = targetBarSX;
					bar.scaleY = targetBarSY;
					dirty = true;
				}
			}
			if (lbl != null) {
				var targetLblX = MID_X + (baseChatLabelX - MID_X) * chatScale;
				var targetLblY = DESIGN_H + shiftBottomY + (baseChatLabelY - DESIGN_H) * chatScale;
				var targetLblSX = baseChatLabelScaleX * chatScale;
				var targetLblSY = baseChatLabelScaleY * chatScale;
				if (Math.abs(lbl.x - targetLblX) > 0.01 || Math.abs(lbl.y - targetLblY) > 0.01) {
					lbl.x = targetLblX;
					lbl.y = targetLblY;
					dirty = true;
				}
				if (Math.abs(lbl.scaleX - targetLblSX) > 0.001 || Math.abs(lbl.scaleY - targetLblSY) > 0.001) {
					lbl.scaleX = targetLblSX;
					lbl.scaleY = targetLblSY;
					dirty = true;
				}
			}
			appliedChatScale = chatScale;
			appliedChatOffY = shiftBottomY;
		}

		var chatHolder = @:privateAccess sHud.mChatHolder;
		if (chatHolder != null) {
			if (trackedChatHolder != chatHolder) {
				trackedChatHolder = chatHolder;
				baseChatHolderX = chatHolder.x;
				baseChatHolderY = chatHolder.y;
				baseChatHolderScaleX = chatHolder.scaleX;
				baseChatHolderScaleY = chatHolder.scaleY;
			}
			var targetHolderX = MID_X + (baseChatHolderX - MID_X) * chatScale;
			var targetHolderY = DESIGN_H + shiftBottomY + (baseChatHolderY - DESIGN_H) * chatScale;
			var targetHolderSX = baseChatHolderScaleX * chatScale;
			var targetHolderSY = baseChatHolderScaleY * chatScale;
			if (Math.abs(chatHolder.x - targetHolderX) > 0.01) {
				chatHolder.x = targetHolderX;
			}
			if (Math.abs(chatHolder.y - targetHolderY) > 0.01) {
				chatHolder.y = targetHolderY;
			}
			if (Math.abs(chatHolder.scaleX - targetHolderSX) > 0.001 || Math.abs(chatHolder.scaleY - targetHolderSY) > 0.001) {
				chatHolder.scaleX = targetHolderSX;
				chatHolder.scaleY = targetHolderSY;
			}
		}

		// Pickup animation destinations
		var dests = @:privateAccess sHud.mDestinations;
		if (dests != null && dests.length > 0) {
			if (trackedDestinations != dests || destAnchors.length != dests.length) {
				trackedDestinations = dests;
				destAnchors = [];
				for (i in 0...dests.length) {
					var pt = dests[i];
					var px = pt != null ? pt.x : MID_X;
					var py = pt != null ? pt.y : MID_Y;
					destAnchors.push(computeDestAnchor(px, py, hudType));
				}
			}
			// Index 0 (mTeamLoot) is excluded from HUD anchoring above, so transform destinations 1..N only.
			for (i in 1...dests.length) {
				var pt = dests[i];
				if (pt != null && i < destAnchors.length) {
					var da = destAnchors[i];
					var s = da.useDockScale ? dockScale : scale;
					pt.x = da.pivotX + shiftXFor(da.dirX, shiftLeftX, shiftRightX) + (da.baseX - da.pivotX) * s;
					pt.y = da.pivotY + shiftYFor(da.dirY, shiftTopY, shiftBottomY) + (da.baseY - da.pivotY) * s;
				}
			}
		}

		if (dirty) {
			@:privateAccess sHud.invalidateBounds();
		}
	}

	function syncFlashHud(uHud:UIHud, fullLeftX:Float, fullRightX:Float,
			shiftLeftX:Float, shiftRightX:Float, shiftTopY:Float, shiftBottomY:Float,
			starW:Int, scale:Float):Void {
		var uRoot = @:privateAccess uHud.mUIRoot;
		var hudType:Int = @:privateAccess uHud.mHudType;
		if (trackedFlashHud != uHud) {
			resetFlashState();
			trackedFlashHud = uHud;
			trackedFlashRoot = uRoot;
			trackedFlashHudType = hudType;
		} else if (trackedFlashRoot != uRoot || trackedFlashHudType != hudType) {
			clearFlashTracking();
			trackedFlashHud = uHud;
			trackedFlashRoot = uRoot;
			trackedFlashHudType = hudType;
		}

		var dockScale = computeDockScale(scale, starW);
		var teamLootMC = @:privateAccess uHud.mTeamLootMC;
		var teamLootClip:Null<FlashDisplayObject> = teamLootMC != null ? teamLootMC.clip : null;
		var flashProfileNode:Null<FlashDisplayObject> = @:privateAccess uHud.mProfileBox;
		var flashXpObj = @:privateAccess uHud.mXpObject;
		var flashXpNode:Null<FlashDisplayObject> = flashXpObj != null ? flashXpObj.root : null;
		var flashProfBulging = @:privateAccess uHud.mProfileBulgeTask != null;
		var flashXpBulging = @:privateAccess uHud.mXpBulgeTask != null;

		if (uRoot != null) {
			var i = 0;
			while (i < uRoot.numChildren) {
				var ch = uRoot.getChildAt(i);
				if (ch != null && ch != teamLootClip) {
					var entry = flashChildMap.get(ch);
					if (entry == null) {
						var dirX = 0;
						var dirY = 0;
						var pivotX = MID_X;
						var pivotY = DESIGN_H;
						var useDockScale = false;
						if (ch.name == "chatLogContainer" || ch.name == "UI_chat") {
							dirX = 0;
							dirY = 1;
							pivotX = MID_X;
							pivotY = DESIGN_H;
							useDockScale = (hudType == 1);
						} else if (ch.name != "UI_center_message") {
							var b = ch.getBounds(uRoot);
							var hasRect = b != null && b.width > 0.0 && b.height > 0.0;
							var centerX = hasRect ? (b.x + b.width * 0.5) : ch.x;
							var centerY = hasRect ? (b.y + b.height * 0.5) : ch.y;
							dirY = classifyCenterY(centerY);
							if (dirY != 0) {
								if (hudType == 1 && dirY > 0) {
									dirX = 0;
									pivotX = MID_X;
									pivotY = DESIGN_H;
									useDockScale = true;
								} else {
									dirX = classifyCenterX(centerX);
									pivotX = resolvePivotX(dirX);
									pivotY = resolvePivotY(dirY);
								}
							}
						}
						var isProf = (ch == flashProfileNode);
						var isXp = (ch == flashXpNode);
						var bScaleX = ch.scaleX;
						var bScaleY = ch.scaleY;
						if (isProf) {
							var pRest:Float = @:privateAccess uHud.mProfileRestScale;
							if (!hasFlashProfileRest) {
								baseFlashProfileRest = (!Math.isNaN(pRest) && pRest > 0.0) ? pRest : bScaleX;
								hasFlashProfileRest = true;
							}
							bScaleX = baseFlashProfileRest;
							bScaleY = baseFlashProfileRest;
						} else if (isXp) {
							var xRest:Float = @:privateAccess uHud.mXpRestScale;
							if (!hasFlashXpRest) {
								baseFlashXpRest = (!Math.isNaN(xRest) && xRest > 0.0) ? xRest : bScaleX;
								hasFlashXpRest = true;
							}
							bScaleX = baseFlashXpRest;
							bScaleY = baseFlashXpRest;
						}
						entry = {
							node: ch,
							baseX: ch.x,
							baseY: ch.y,
							baseScaleX: bScaleX,
							baseScaleY: bScaleY,
							pivotX: pivotX,
							pivotY: pivotY,
							dirX: dirX,
							dirY: dirY,
							useDockScale: useDockScale,
							isProfile: isProf,
							isXpRoot: isXp
						};
						flashChildMap.set(ch, entry);
						flashChildren.push(entry);
					}
					if (entry.dirY != 0) {
						var s = entry.useDockScale ? dockScale : scale;
						var targetX = entry.pivotX + shiftXFor(entry.dirX, shiftLeftX, shiftRightX) + (entry.baseX - entry.pivotX) * s;
						var targetY = entry.pivotY + shiftYFor(entry.dirY, shiftTopY, shiftBottomY) + (entry.baseY - entry.pivotY) * s;
						if (Math.abs(ch.x - targetX) > 0.01) {
							ch.x = targetX;
						}
						if (Math.abs(ch.y - targetY) > 0.01) {
							ch.y = targetY;
						}
						if (entry.isProfile) {
							@:privateAccess uHud.mProfileRestScale = baseFlashProfileRest * s;
						} else if (entry.isXpRoot) {
							@:privateAccess uHud.mXpRestScale = baseFlashXpRest * s;
						}
						var skipScale = (entry.isProfile && flashProfBulging) || (entry.isXpRoot && flashXpBulging);
						if (!skipScale) {
							var targetSX = entry.baseScaleX * s;
							var targetSY = entry.baseScaleY * s;
							if (Math.abs(ch.scaleX - targetSX) > 0.001 || Math.abs(ch.scaleY - targetSY) > 0.001) {
								ch.scaleX = targetSX;
								ch.scaleY = targetSY;
							}
						}
					}
				}
				i++;
			}
		}

		var optsClip = @:privateAccess uHud.mOptionsClip;
		if (optsClip != null) {
			if (trackedFlashOptions != optsClip) {
				trackedFlashOptions = optsClip;
				baseFlashOptionsX = optsClip.x;
				baseFlashOptionsY = optsClip.y;
				baseFlashOptionsScaleX = optsClip.scaleX;
				baseFlashOptionsScaleY = optsClip.scaleY;
			}
			var targetOptsX = DESIGN_W + shiftRightX + (baseFlashOptionsX - DESIGN_W) * scale;
			var targetOptsY = shiftTopY + baseFlashOptionsY * scale;
			var targetOptsSX = baseFlashOptionsScaleX * scale;
			var targetOptsSY = baseFlashOptionsScaleY * scale;
			if (Math.abs(optsClip.x - targetOptsX) > 0.01) {
				optsClip.x = targetOptsX;
			}
			if (Math.abs(optsClip.y - targetOptsY) > 0.01) {
				optsClip.y = targetOptsY;
			}
			if (Math.abs(optsClip.scaleX - targetOptsSX) > 0.001 || Math.abs(optsClip.scaleY - targetOptsSY) > 0.001) {
				optsClip.scaleX = targetOptsSX;
				optsClip.scaleY = targetOptsSY;
			}
		}

		var stacksHud = @:privateAccess uHud.mStacksHud;
		var stacksRoot:Null<FlashDisplayObject> = stacksHud != null ? @:privateAccess stacksHud.mUIRoot : null;
		if (stacksRoot != null) {
			if (trackedFlashStacks != stacksRoot) {
				trackedFlashStacks = stacksRoot;
				baseFlashStacksX = stacksRoot.x;
				baseFlashStacksY = stacksRoot.y;
				baseFlashStacksScaleX = stacksRoot.scaleX;
				baseFlashStacksScaleY = stacksRoot.scaleY;
			}
			var targetStacksX = shiftLeftX + baseFlashStacksX * scale;
			var targetStacksY = shiftTopY + baseFlashStacksY * scale;
			var targetStacksSX = baseFlashStacksScaleX * scale;
			var targetStacksSY = baseFlashStacksScaleY * scale;
			if (Math.abs(stacksRoot.x - targetStacksX) > 0.01) {
				stacksRoot.x = targetStacksX;
			}
			if (Math.abs(stacksRoot.y - targetStacksY) > 0.01) {
				stacksRoot.y = targetStacksY;
			}
			if (Math.abs(stacksRoot.scaleX - targetStacksSX) > 0.001 || Math.abs(stacksRoot.scaleY - targetStacksSY) > 0.001) {
				stacksRoot.scaleX = targetStacksSX;
				stacksRoot.scaleY = targetStacksSY;
			}
		}

		var buffBtns = @:privateAccess uHud.mBuffIconButtons;
		if (buffBtns != null) {
			var buffIdx = 0;
			var buffScale = hudType == 1 ? dockScale : scale;
			var buffPivotX = hudType == 1 ? MID_X : 0.0;
			var buffDirX = hudType == 1 ? 0 : -1;
			var buffXOffset = hudType == 1 ? 455.0 : 424.0;
			var baseBuffY = hudType == 1 ? 865.0 : 980.0;
			for (btn in buffBtns) {
				if (btn != null && btn.root != null) {
					var baseBuffX = buffXOffset + 63.0 * buffIdx;
					var targetBX = buffPivotX + shiftXFor(buffDirX, shiftLeftX, shiftRightX) + (baseBuffX - buffPivotX) * buffScale;
					var targetBY = DESIGN_H + shiftBottomY + (baseBuffY - DESIGN_H) * buffScale;
					if (Math.abs(btn.root.x - targetBX) > 0.01 || Math.abs(btn.root.y - targetBY) > 0.01) {
						btn.root.x = targetBX;
						btn.root.y = targetBY;
					}
					if (Math.abs(btn.root.scaleX - buffScale) > 0.001 || Math.abs(btn.root.scaleY - buffScale) > 0.001) {
						btn.root.scaleX = buffScale;
						btn.root.scaleY = buffScale;
					}
				}
				buffIdx++;
			}
		}

		// Replace destination vectors cleanly so UIHud static TEAM_*/PROFILE_* constants are never mutated.
		var curDests:Array<Vector3D> = [
			@:privateAccess uHud.mTeamLootDestination,
			@:privateAccess uHud.mProfileDestination,
			@:privateAccess uHud.mCoinsDestination,
			@:privateAccess uHud.mCashDestination,
			@:privateAccess uHud.mExpDestination,
			@:privateAccess uHud.mCrowdDestination
		];
		if (!flashDestCaptured && curDests[0] != null) {
			flashDestCaptured = true;
			flashBaseDests = [];
			flashAppliedDests = [];
			flashDestMeta = [];
			for (d in curDests) {
				if (d != null) {
					flashBaseDests.push(new Vector3D(d.x, d.y, d.z));
					flashAppliedDests.push(new Vector3D(d.x, d.y, d.z));
					flashDestMeta.push(computeDestAnchor(d.x, d.y, hudType));
				} else {
					flashBaseDests.push(null);
					flashAppliedDests.push(null);
					flashDestMeta.push(null);
				}
			}
		}
		if (flashDestCaptured && flashBaseDests.length == 6 && flashAppliedDests.length == 6 && flashDestMeta.length == 6) {
			@:privateAccess uHud.mTeamLootDestination = flashBaseDests[0];
			@:privateAccess uHud.mProfileDestination = updateDest(flashAppliedDests[1], flashBaseDests[1], flashDestMeta[1], shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, scale, dockScale);
			@:privateAccess uHud.mCoinsDestination = updateDest(flashAppliedDests[2], flashBaseDests[2], flashDestMeta[2], shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, scale, dockScale);
			@:privateAccess uHud.mCashDestination = updateDest(flashAppliedDests[3], flashBaseDests[3], flashDestMeta[3], shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, scale, dockScale);
			@:privateAccess uHud.mExpDestination = updateDest(flashAppliedDests[4], flashBaseDests[4], flashDestMeta[4], shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, scale, dockScale);
			@:privateAccess uHud.mCrowdDestination = updateDest(flashAppliedDests[5], flashBaseDests[5], flashDestMeta[5], shiftLeftX, shiftRightX, shiftTopY, shiftBottomY, scale, dockScale);
		}
		var offMgr:Dynamic = Reflect.field(uHud, "mOffScreenPlayerManager");
		if (offMgr != null) {
			var rect:openfl.geom.Rectangle = Std.downcast(Reflect.field(offMgr, "mEffectRect"), openfl.geom.Rectangle);
			if (rect != null) {
				var rx = 50.0 + fullLeftX;
				var ry = 100.0 + shiftTopY;
				var rw = 1810.0 + (fullRightX - fullLeftX);
				var rh = 855.0 + (shiftBottomY - shiftTopY);
				if (rect.x != rx || rect.y != ry || rect.width != rw || rect.height != rh) {
					rect.setTo(rx, ry, rw, rh);
				}
			}
		}
	}

	static function findClipChild(c:FlashContainer, name:String):Null<FlashDisplayObject> {
		var ch = c.getChildByName(name);
		if (ch != null) {
			return ch;
		}
		return Std.downcast(Reflect.field(c, name), FlashDisplayObject);
	}

	function syncDungeonOverlays(facade:DBFacade, fullLeftX:Float, fullRightX:Float,
			shiftLeftX:Float, shiftRightX:Float, shiftTopY:Float, shiftBottomY:Float):Void {
		// 1. Root text fields directly on facade.scalingRoot (added via Facade.addRootDisplayObject).
		var scalingRoot:Null<FlashContainer> = facade.scalingRoot;
		if (scalingRoot != null) {
			var foundSession = (trackedSessionId != null && trackedSessionId.parent == scalingRoot)
				? trackedSessionId : scalingRoot.getChildByName("SessionIdTextField");
			if (foundSession != null) {
				trackedSessionId = foundSession;
				var sx = fullLeftX;
				var sy = -2.0 + shiftTopY;
				if (Math.abs(foundSession.x - sx) > 0.1) foundSession.x = sx;
				if (Math.abs(foundSession.y - sy) > 0.1) foundSession.y = sy;
			} else if (trackedSessionId != null && trackedSessionId.stage == null) {
				trackedSessionId = null;
			}

			var foundFps = (trackedFpsField != null && trackedFpsField.parent == scalingRoot)
				? trackedFpsField : scalingRoot.getChildByName("FpsDebugTextField");
			if (foundFps != null) {
				trackedFpsField = foundFps;
				var fx = fullLeftX;
				var fy = 20.0 + shiftTopY;
				if (Math.abs(foundFps.x - fx) > 0.1) foundFps.x = fx;
				if (Math.abs(foundFps.y - fy) > 0.1) foundFps.y = fy;
			} else if (trackedFpsField != null && trackedFpsField.stage == null) {
				trackedFpsField = null;
			}

			var foundReconnect = (trackedReconnectField != null && trackedReconnectField.parent == scalingRoot)
				? trackedReconnectField : scalingRoot.getChildByName("ReconnectingIndicator");
			if (foundReconnect != null) {
				trackedReconnectField = foundReconnect;
				var ry = 40.0 + shiftTopY;
				if (Math.abs(foundReconnect.y - ry) > 0.1) foundReconnect.y = ry;
			} else if (trackedReconnectField != null && trackedReconnectField.stage == null) {
				trackedReconnectField = null;
			}
		}

		// 2. Layer 105 (POPUP): Revive panel (Bottom-Right), Lord Dinglepus (Bottom-Left), Spectate Spacebar prompt (Top-Left).
		var sgm = facade.sceneGraphManager;
		var foundRevive:Null<FlashContainer> = null;
		var foundHitTab:Null<FlashContainer> = null;
		var popupLayer:Null<FlashContainer> = sgm != null ? sgm.getLayer(SceneGraphManager.POPUP) : null;
		if (popupLayer != null) {
			var pCount = popupLayer.numChildren;
			for (i in 0...pCount) {
				var c = Std.downcast(popupLayer.getChildAt(i), FlashContainer);
				if (c == null) {
					continue;
				}
				if (foundRevive == null && findClipChild(c, "prompt_heading") != null
					&& (findClipChild(c, "prompt_button_1_buy_me") != null || findClipChild(c, "revive_king") != null)) {
					foundRevive = c;
				} else if (foundHitTab == null && findClipChild(c, "tab") != null && findClipChild(c, "label") != null
					&& findClipChild(c, "icon") == null && findClipChild(c, "prompt_heading") == null) {
					foundHitTab = c;
				}
			}
		}

		if (foundRevive != null) {
			if (foundRevive != trackedRevivePanel) {
				trackedRevivePanel = foundRevive;
				baseReviveX = foundRevive.x;
				baseReviveY = foundRevive.y;
				trackedReviveKing = null;
				hasBaseKing = false;
			}
			var rpx = baseReviveX + shiftRightX;
			var rpy = baseReviveY + shiftBottomY;
			if (Math.abs(foundRevive.x - rpx) > 0.1) foundRevive.x = rpx;
			if (Math.abs(foundRevive.y - rpy) > 0.1) foundRevive.y = rpy;

			var king = findClipChild(foundRevive, "revive_king");
			if (king != null && king.parent == foundRevive && foundRevive.parent != null
				&& foundRevive.scaleX > 0.001 && foundRevive.scaleY > 0.001) {
				if (!hasBaseKing || king != trackedReviveKing) {
					trackedReviveKing = king;
					baseKingX = king.x;
					baseKingY = king.y;
					hasBaseKing = true;
				}
				var kb = king.getBounds(foundRevive.parent);
				var dxWorld = fullLeftX - kb.left;
				var dyWorld = (DESIGN_H + shiftBottomY) - kb.bottom;
				if (Math.abs(dxWorld) > 0.5) {
					king.x += dxWorld / foundRevive.scaleX;
				}
				if (Math.abs(dyWorld) > 0.5) {
					king.y += dyWorld / foundRevive.scaleY;
				}
			}
		} else if (trackedRevivePanel != null) {
			trackedRevivePanel = null;
			trackedReviveKing = null;
			hasBaseKing = false;
		}

		if (foundHitTab != null) {
			if (foundHitTab != trackedHitTab) {
				trackedHitTab = foundHitTab;
				var isSlideIn = foundHitTab.x < 19.5;
				hitTabBaseX = isSlideIn ? 20.0 : foundHitTab.x;
				hitTabBaseY = foundHitTab.y;
				if (isSlideIn && facade.mTween != null) {
					facade.mTween.killTweensOf(cast foundHitTab);
					foundHitTab.x = foundHitTab.x + shiftLeftX;
					foundHitTab.y = hitTabBaseY + shiftTopY;
					facade.mTween.tweenMaxTo(cast foundHitTab, 0.5, cast { x: hitTabBaseX + shiftLeftX, y: hitTabBaseY + shiftTopY });
				} else {
					foundHitTab.x = hitTabBaseX + shiftLeftX;
					foundHitTab.y = hitTabBaseY + shiftTopY;
				}
				lastHitTabOffX = shiftLeftX;
				lastHitTabOffY = shiftTopY;
			} else if (Math.abs(shiftLeftX - lastHitTabOffX) > 0.1 || Math.abs(shiftTopY - lastHitTabOffY) > 0.1) {
				if (facade.mTween != null) {
					facade.mTween.killTweensOf(cast foundHitTab);
				}
				foundHitTab.x = hitTabBaseX + shiftLeftX;
				foundHitTab.y = hitTabBaseY + shiftTopY;
				lastHitTabOffX = shiftLeftX;
				lastHitTabOffY = shiftTopY;
			}
		} else if (trackedHitTab != null) {
			trackedHitTab = null;
			lastHitTabOffX = Math.NaN;
			lastHitTabOffY = Math.NaN;
		}

		// 3. Layer 50 (UI): NewsFeed alerts (Top-Right).
		overlayScanGen++;
		var uHud = Std.downcast(facade.hud, UIHud);
		var skipHud:Null<FlashDisplayObject> = (uHud != null) ? uHud : trackedFlashHud;
		var uiLayer:Null<FlashContainer> = sgm != null ? sgm.getLayer(SceneGraphManager.UI) : null;
		if (uiLayer != null) {
			var uCount = uiLayer.numChildren;
			for (i in 0...uCount) {
				var obj = uiLayer.getChildAt(i);
				if (obj == null || obj == skipHud || !obj.visible) {
					continue;
				}
				var c = Std.downcast(obj, FlashContainer);
				if (c != null && findClipChild(c, "label") != null && findClipChild(c, "icon") != null
					&& findClipChild(c, "prompt_heading") == null && findClipChild(c, "tab") == null) {
					applyNewsFeedToast(facade, c, fullRightX, shiftTopY);
				}
			}
		}

		// Prune disappeared NewsFeed toasts.
		var i = newsFeedList.length - 1;
		while (i >= 0) {
			var a = newsFeedList[i];
			if (a.stamp != overlayScanGen || a.node.stage == null) {
				newsFeedMap.remove(a.node);
				newsFeedList.splice(i, 1);
			}
			i--;
		}

		overlaysAnchored = true;
	}

	function applyNewsFeedToast(facade:DBFacade, c:FlashContainer, shiftRightX:Float, shiftTopY:Float):Void {
		var anchor = newsFeedMap.get(c);
		if (anchor == null) {
			if (c.x >= 1919.0 && facade.mTween != null) {
				var destX = c.x - c.width * 0.5 + 13.0;
				facade.mTween.killTweensOf(cast c);
				c.x = c.x + shiftRightX;
				c.y = c.y + shiftTopY;
				facade.mTween.tweenMaxTo(cast c, 0.25, cast { x: destX + shiftRightX });
			} else {
				c.x += shiftRightX;
				c.y += shiftTopY;
			}
			anchor = {
				node: c,
				appliedOffX: shiftRightX,
				appliedOffY: shiftTopY,
				stamp: overlayScanGen
			};
			newsFeedMap.set(c, anchor);
			newsFeedList.push(anchor);
		} else {
			anchor.stamp = overlayScanGen;
			if (Math.abs(shiftRightX - anchor.appliedOffX) > 0.1 || Math.abs(shiftTopY - anchor.appliedOffY) > 0.1) {
				c.x += (shiftRightX - anchor.appliedOffX);
				c.y += (shiftTopY - anchor.appliedOffY);
				anchor.appliedOffX = shiftRightX;
				anchor.appliedOffY = shiftTopY;
			}
		}
	}

	function resetDungeonOverlays(facade:Null<DBFacade> = null):Void {
		if (trackedSessionId != null) {
			if (trackedSessionId.stage != null) {
				trackedSessionId.x = 0.0;
				trackedSessionId.y = -2.0;
			}
			trackedSessionId = null;
		}
		if (trackedFpsField != null) {
			if (trackedFpsField.stage != null) {
				trackedFpsField.x = 0.0;
				trackedFpsField.y = 20.0;
			}
			trackedFpsField = null;
		}
		if (trackedReconnectField != null) {
			if (trackedReconnectField.stage != null) {
				trackedReconnectField.y = 40.0;
			}
			trackedReconnectField = null;
		}
		if (trackedRevivePanel != null) {
			if (trackedRevivePanel.stage != null) {
				trackedRevivePanel.x = baseReviveX;
				trackedRevivePanel.y = baseReviveY;
				if (hasBaseKing && trackedReviveKing != null && trackedReviveKing.parent == trackedRevivePanel) {
					trackedReviveKing.x = baseKingX;
					trackedReviveKing.y = baseKingY;
				}
			}
			trackedRevivePanel = null;
			trackedReviveKing = null;
			hasBaseKing = false;
		}
		if (trackedHitTab != null) {
			if (facade != null && facade.mTween != null) {
				facade.mTween.killTweensOf(cast trackedHitTab);
			}
			if (trackedHitTab.stage != null) {
				trackedHitTab.x = hitTabBaseX;
				trackedHitTab.y = hitTabBaseY;
			}
			trackedHitTab = null;
			lastHitTabOffX = Math.NaN;
			lastHitTabOffY = Math.NaN;
		}
		for (a in newsFeedList) {
			if (a.node != null && a.node.stage != null) {
				a.node.x -= a.appliedOffX;
				a.node.y -= a.appliedOffY;
			}
		}
		newsFeedMap.clear();
		newsFeedList = [];
		overlaysAnchored = false;
	}

	static inline function updateDest(dst:Null<Vector3D>, base:Null<Vector3D>, meta:Null<DestAnchor>,
			shiftLeftX:Float, shiftRightX:Float, shiftTopY:Float, shiftBottomY:Float,
			scale:Float, dockScale:Float):Null<Vector3D> {
		if (dst == null || base == null || meta == null) {
			return null;
		}
		var s = meta.useDockScale ? dockScale : scale;
		var tx = meta.pivotX + shiftXFor(meta.dirX, shiftLeftX, shiftRightX) + (meta.baseX - meta.pivotX) * s;
		var ty = meta.pivotY + shiftYFor(meta.dirY, shiftTopY, shiftBottomY) + (meta.baseY - meta.pivotY) * s;
		dst.setTo(tx, ty, base.z);
		return dst;
	}

	function resetStarlingState():Void {
		for (entry in starlingChildren) {
			if (entry.node != null) {
				if (Math.abs(entry.node.x - entry.baseX) > 0.01) {
					entry.node.x = entry.baseX;
				}
				if (Math.abs(entry.node.y - entry.baseY) > 0.01) {
					entry.node.y = entry.baseY;
				}
				if (Math.abs(entry.node.scaleX - entry.baseScaleX) > 0.001 || Math.abs(entry.node.scaleY - entry.baseScaleY) > 0.001) {
					entry.node.scaleX = entry.baseScaleX;
					entry.node.scaleY = entry.baseScaleY;
				}
			}
		}
		if (trackedStacksRoot != null) {
			trackedStacksRoot.x = baseStacksX;
			trackedStacksRoot.y = baseStacksY;
			trackedStacksRoot.scaleX = baseStacksScaleX;
			trackedStacksRoot.scaleY = baseStacksScaleY;
		}
		if (trackedOptionsRoot != null) {
			trackedOptionsRoot.x = baseOptionsX;
			trackedOptionsRoot.y = baseOptionsY;
			trackedOptionsRoot.scaleX = baseOptionsScaleX;
			trackedOptionsRoot.scaleY = baseOptionsScaleY;
		}
		if (trackedChatPrompt != null) {
			var bar = @:privateAccess trackedChatPrompt.mBar;
			if (bar != null) {
				bar.x = baseChatBarX;
				bar.y = baseChatBarY;
				bar.scaleX = baseChatBarScaleX;
				bar.scaleY = baseChatBarScaleY;
			}
			var lbl = @:privateAccess trackedChatPrompt.mLabel;
			if (lbl != null) {
				lbl.x = baseChatLabelX;
				lbl.y = baseChatLabelY;
				lbl.scaleX = baseChatLabelScaleX;
				lbl.scaleY = baseChatLabelScaleY;
			}
		}
		if (trackedChatHolder != null) {
			trackedChatHolder.x = baseChatHolderX;
			trackedChatHolder.y = baseChatHolderY;
			trackedChatHolder.scaleX = baseChatHolderScaleX;
			trackedChatHolder.scaleY = baseChatHolderScaleY;
		}
		if (trackedDestinations != null) {
			for (i in 0...trackedDestinations.length) {
				if (trackedDestinations[i] != null && i < destAnchors.length) {
					trackedDestinations[i].x = destAnchors[i].baseX;
					trackedDestinations[i].y = destAnchors[i].baseY;
				}
			}
		}
		if (trackedStarlingHud != null) {
			if (hasProfileRest) {
				@:privateAccess trackedStarlingHud.mProfileRest = baseProfileRest;
			}
			if (hasXpRest) {
				@:privateAccess trackedStarlingHud.mXpRest = baseXpRest;
			}
			var offScreen:Null<StarlingOffScreenManager> = @:privateAccess trackedStarlingHud.mOffScreen;
			if (offScreen != null) {
				var boundsRect = @:privateAccess offScreen.mBounds;
				if (boundsRect != null) {
					boundsRect.setTo(50.0, 100.0, DESIGN_W - 110.0, DESIGN_H - 225.0);
				}
			}
			var hudBuffs:Null<Vector<StarlingBuff>> = @:privateAccess trackedStarlingHud.mBuffViews;
			if (hudBuffs != null) {
				var baseBuffX0 = trackedHudType == 1 ? 455.0 : 424.0;
				var baseBuffY = trackedHudType == 1 ? 865.0 : 980.0;
				var bi = 0;
				for (bv in hudBuffs) {
					if (bv != null && bv.root != null) {
						bv.root.x = baseBuffX0 + 63.0 * bi;
						bv.root.y = baseBuffY;
						bv.root.scaleX = 1.0;
						bv.root.scaleY = 1.0;
					}
					bi++;
				}
			}
			@:privateAccess trackedStarlingHud.invalidateBounds();
		}
		clearStarlingTracking();
	}

	function clearStarlingTracking():Void {
		starlingChildMap.clear();
		starlingChildren = [];
		offScreenSet.clear();
		trackedStarlingHud = null;
		trackedViewRoot = null;
		trackedHudType = -1;
		hasProfileRest = false;
		hasXpRest = false;
		trackedStacksRoot = null;
		trackedOptionsRoot = null;
		trackedChatPrompt = null;
		chatPromptBaked = false;
		chatLabelBaked = false;
		appliedChatScale = 1.0;
		appliedChatOffY = 0.0;
		trackedChatHolder = null;
		trackedDestinations = null;
		destAnchors = [];
	}

	function resetFlashState():Void {
		for (entry in flashChildren) {
			if (entry.node != null) {
				entry.node.x = entry.baseX;
				entry.node.y = entry.baseY;
				entry.node.scaleX = entry.baseScaleX;
				entry.node.scaleY = entry.baseScaleY;
			}
		}
		if (trackedFlashOptions != null) {
			trackedFlashOptions.x = baseFlashOptionsX;
			trackedFlashOptions.y = baseFlashOptionsY;
			trackedFlashOptions.scaleX = baseFlashOptionsScaleX;
			trackedFlashOptions.scaleY = baseFlashOptionsScaleY;
		}
		if (trackedFlashStacks != null) {
			trackedFlashStacks.x = baseFlashStacksX;
			trackedFlashStacks.y = baseFlashStacksY;
			trackedFlashStacks.scaleX = baseFlashStacksScaleX;
			trackedFlashStacks.scaleY = baseFlashStacksScaleY;
		}
		if (trackedFlashHud != null) {
			if (hasFlashProfileRest) {
				@:privateAccess trackedFlashHud.mProfileRestScale = baseFlashProfileRest;
			}
			if (hasFlashXpRest) {
				@:privateAccess trackedFlashHud.mXpRestScale = baseFlashXpRest;
			}
			var buffBtns = @:privateAccess trackedFlashHud.mBuffIconButtons;
			if (buffBtns != null) {
				var baseBuffX0 = trackedFlashHudType == 1 ? 455.0 : 424.0;
				var baseBuffY = trackedFlashHudType == 1 ? 865.0 : 980.0;
				var bi = 0;
				for (btn in buffBtns) {
					if (btn != null && btn.root != null) {
						btn.root.x = baseBuffX0 + 63.0 * bi;
						btn.root.y = baseBuffY;
						btn.root.scaleX = 1.0;
						btn.root.scaleY = 1.0;
					}
					bi++;
				}
			}
			if (flashDestCaptured && flashBaseDests.length == 6) {
				@:privateAccess trackedFlashHud.mTeamLootDestination = flashBaseDests[0];
				@:privateAccess trackedFlashHud.mProfileDestination = flashBaseDests[1];
				@:privateAccess trackedFlashHud.mCoinsDestination = flashBaseDests[2];
				@:privateAccess trackedFlashHud.mCashDestination = flashBaseDests[3];
				@:privateAccess trackedFlashHud.mExpDestination = flashBaseDests[4];
				@:privateAccess trackedFlashHud.mCrowdDestination = flashBaseDests[5];
			}
			var offMgr:Dynamic = Reflect.field(trackedFlashHud, "mOffScreenPlayerManager");
			if (offMgr != null) {
				var rect:openfl.geom.Rectangle = Std.downcast(Reflect.field(offMgr, "mEffectRect"), openfl.geom.Rectangle);
				if (rect != null) {
					rect.setTo(50.0, 100.0, 1810.0, 855.0);
				}
			}
		}
		clearFlashTracking();
	}

	function clearFlashTracking():Void {
		flashChildMap.clear();
		flashChildren = [];
		trackedFlashHud = null;
		trackedFlashRoot = null;
		trackedFlashHudType = -1;
		hasFlashProfileRest = false;
		hasFlashXpRest = false;
		trackedFlashOptions = null;
		trackedFlashStacks = null;
		flashDestCaptured = false;
		flashBaseDests = [];
		flashAppliedDests = [];
		flashDestMeta = [];
	}

	public function destroy():Void {
		resetDungeonOverlays(trackedFacade);
		resetStarlingState();
		resetFlashState();
		trackedFacade = null;
		lastAppliedFullLeftX = 0.0;
		lastAppliedFullRightX = 0.0;
		lastAppliedLeftX = 0.0;
		lastAppliedRightX = 0.0;
		lastAppliedTopY = 0.0;
		lastAppliedBottomY = 0.0;
		lastAppliedScale = 1.0;
	}
}
