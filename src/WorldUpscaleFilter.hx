package mods.display_tweaks;

/**
 * World-only Starling GPU upscaler, sharpening, and revive-color filter implementing
 * AMD FidelityFX Super Resolution 1.0 (FsrEasuF 12-tap + FsrRcasF) and
 * 9-tap AMD FidelityFX Contrast Adaptive Sharpening (CAS) in AGAL v2.
 *
 * Derived in part from AMD FidelityFX (ffx_fsr1.h / ffx_cas.h), MIT License:
 * Copyright (c) 2021 Advanced Micro Devices, Inc. All rights reserved.
 */

import openfl.display3D.Context3D;
import openfl.geom.Matrix3D;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import starling.core.Starling;
import starling.display.BlendMode;
import starling.filters.FilterHelper;
import starling.filters.FragmentFilter;
import starling.filters.IFilterHelper;
import starling.rendering.FilterEffect;
import starling.rendering.IndexData;
import starling.rendering.Painter;
import starling.rendering.Program;
import starling.rendering.VertexData;
import starling.textures.Texture;
import starling.textures.TextureSmoothing;
import starling.utils.MatrixUtil;
import starling.utils.RenderUtil;

class WorldUpscaleFilter extends FragmentFilter {
	public static inline final MODE_OFF = "off";
	public static inline final MODE_FSR1 = "fsr1";
	public static inline final MODE_CAS = "cas";

	public static inline final SHADER_PASSTHROUGH = 0;
	public static inline final SHADER_EASU = 1;
	public static inline final SHADER_RCAS = 2;
	public static inline final SHADER_CAS = 3;

	static var sProjMat:Matrix3D = new Matrix3D();
	static var sPoolBounds:Rectangle = new Rectangle();

	public var disposed(default, null):Bool = false;

	var upscaleMode:String = MODE_OFF;
	var sharpnessPct:Float = 80.0;
	var hasColorMatrix:Bool = false;
	var colorMatrixData:Array<Float> = null;
	var logFn:Null<String->Void>;
	var shaderFallbackActive:Bool = false;
	var shaderFallbackLogged:Bool = false;

	var passEffect:WorldUpscaleEffect;
	var easuEffect:WorldUpscaleEffect;
	var rcasEffect:WorldUpscaleEffect;
	var casEffect:WorldUpscaleEffect;
	var worldVerts:VertexData;
	var worldIndices:IndexData;

	// Native-resolution render target used between EASU/bilinear pre-pass and RCAS/CAS.
	var poolTexA:Texture;
	var poolPixW:Int = 0;
	var poolPixH:Int = 0;

	public function new(?logFn:String->Void) {
		super();
		this.logFn = logFn;
		alwaysDrawToBackBuffer = true;
		passEffect = new WorldUpscaleEffect(SHADER_PASSTHROUGH);
		easuEffect = new WorldUpscaleEffect(SHADER_EASU);
		rcasEffect = new WorldUpscaleEffect(SHADER_RCAS);
		casEffect = new WorldUpscaleEffect(SHADER_CAS);
		worldVerts = new VertexData(FilterEffect.VERTEX_FORMAT, 4);
		worldIndices = new IndexData(6);
		worldIndices.addQuad(0, 1, 2, 3);
	}

	inline function effectForShader(kind:Int):WorldUpscaleEffect {
		return switch (kind) {
			case SHADER_EASU: easuEffect;
			case SHADER_RCAS: rcasEffect;
			case SHADER_CAS: casEffect;
			default: passEffect;
		};
	}

	public function configure(mode:String, sharpness:Float):Void {
		var normMode = mode != null ? mode : MODE_OFF;
		var clampedSharp = Math.max(0.0, Math.min(100.0, sharpness));
		if (upscaleMode != normMode || Math.abs(sharpnessPct - clampedSharp) > 0.01) {
			upscaleMode = normMode;
			sharpnessPct = clampedSharp;
			setRequiresRedraw();
		}
	}

	public function setColorMatrix(matrix:Null<Array<Float>>):Void {
		if (matrix == null || matrix.length < 20) {
			if (hasColorMatrix) {
				hasColorMatrix = false;
				colorMatrixData = null;
				setRequiresRedraw();
			}
			return;
		}
		var changed = !hasColorMatrix || colorMatrixData == null || colorMatrixData.length < 20;
		if (!changed) {
			for (i in 0...20) {
				if (Math.abs(colorMatrixData[i] - matrix[i]) > 0.0001) {
					changed = true;
					break;
				}
			}
		}
		if (changed) {
			hasColorMatrix = true;
			colorMatrixData = [for (i in 0...20) matrix[i]];
			setRequiresRedraw();
		}
	}

	override public function get_numPasses():Int {
		// FilterHelper supplies input0 and the optional final output target;
		// two-stage passes hand off through poolTexA at native output pixel resolution.
		return 1;
	}

	override function onContextCreated(event:Dynamic) {
		shaderFallbackActive = false;
		shaderFallbackLogged = false;
		disposePoolTextures();
		if (passEffect != null) passEffect.resetProgramCache();
		if (easuEffect != null) easuEffect.resetProgramCache();
		if (rcasEffect != null) rcasEffect.resetProgramCache();
		if (casEffect != null) casEffect.resetProgramCache();
		super.onContextCreated(event);
	}

	override public function dispose() {
		disposed = true;
		disposePoolTextures();
		if (passEffect != null) {
			passEffect.dispose();
			passEffect = null;
		}
		if (easuEffect != null) {
			easuEffect.dispose();
			easuEffect = null;
		}
		if (rcasEffect != null) {
			rcasEffect.dispose();
			rcasEffect = null;
		}
		if (casEffect != null) {
			casEffect.dispose();
			casEffect = null;
		}
		colorMatrixData = null;
		worldVerts = null;
		worldIndices = null;
		super.dispose();
	}

	function disposePoolTextures():Void {
		if (poolTexA != null) {
			poolTexA.dispose();
			poolTexA = null;
		}
		poolPixW = 0;
		poolPixH = 0;
	}

	function ensurePoolTexture(pixW:Int, pixH:Int):Bool {
		if (pixW < 1 || pixH < 1) {
			return false;
		}
		var maxDim = Texture.getMaxSize("bgra");
		var targetW = pixW;
		var targetH = pixH;
		if (targetW > maxDim || targetH > maxDim) {
			var clampFactor = Math.min(maxDim / targetW, maxDim / targetH);
			targetW = Math.floor(targetW * clampFactor);
			targetH = Math.floor(targetH * clampFactor);
			if (targetW < 1) targetW = 1;
			if (targetH < 1) targetH = 1;
		}
		if (poolTexA == null || poolPixW != targetW || poolPixH != targetH) {
			disposePoolTextures();
			poolTexA = Texture.empty(targetW * 1.0, targetH * 1.0, true, false, true, 1.0, "bgra");
			poolPixW = targetW;
			poolPixH = targetH;
		}
		return poolTexA != null;
	}

	function fallbackPassthrough(painter:Painter, helper:IFilterHelper, fh:FilterHelper, input0:Texture, input1:Texture,
			input2:Texture, input3:Texture, bounds:Rectangle):Texture {
		disposePoolTextures();
		if (!hasColorMatrix) {
			return super.process(painter, helper, input0, input1, input2, input3);
		}
		try {
			var slot:Texture = helper.getTexture(1.0);
			renderPass(painter, fh, input0, slot, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, true);
			return slot;
		} catch (_:Dynamic) {
			return super.process(painter, helper, input0, input1, input2, input3);
		}
	}

	override public function process(painter:Painter, helper:IFilterHelper, input0:Texture = null, input1:Texture = null, input2:Texture = null,
			input3:Texture = null):Texture {
		if (input0 == null || passEffect == null || easuEffect == null || rcasEffect == null || casEffect == null || worldVerts == null || worldIndices == null) {
			return super.process(painter, helper, input0, input1, input2, input3);
		}
		if (upscaleMode == MODE_OFF && !hasColorMatrix) {
			disposePoolTextures();
			return super.process(painter, helper, input0, input1, input2, input3);
		}

		var sharp01 = Math.max(0.0, Math.min(1.0, sharpnessPct / 100.0));
		var wantSharpen = sharp01 > 0.005;

		var fh = Std.downcast(helper, FilterHelper);
		var bounds:Rectangle = fh != null ? fh.targetBounds : null;
		var outW = bounds != null && bounds.width >= 1 ? bounds.width : input0.width;
		var outH = bounds != null && bounds.height >= 1 ? bounds.height : input0.height;
		var targetScale = Starling.contentScaleFactor > 0 ? Starling.contentScaleFactor : 1.0;

		var outPixW:Int;
		var outPixH:Int;
		if (fh != null && fh.renderTarget != null) {
			var rtScale = fh.renderTarget.scale > 0 ? fh.renderTarget.scale : 1.0;
			outPixW = Math.round(outW * rtScale);
			outPixH = Math.round(outH * rtScale);
		} else if (painter != null && painter.backBufferWidth > 0 && painter.backBufferHeight > 0) {
			outPixW = painter.backBufferWidth;
			outPixH = painter.backBufferHeight;
		} else {
			outPixW = Math.round(outW * targetScale);
			outPixH = Math.round(outH * targetScale);
		}
		if (outPixW < 1) outPixW = 1;
		if (outPixH < 1) outPixH = 1;

		var inPixW = input0.nativeWidth;
		var inPixH = input0.nativeHeight;
		var needsUpscale = (inPixW < outPixW - 1.0) || (inPixH < outPixH - 1.0);
		var needsDownscale = (inPixW > outPixW + 1.0) || (inPixH > outPixH + 1.0);
		var sizeMismatch = needsUpscale || needsDownscale;

		if (shaderFallbackActive || upscaleMode == MODE_OFF) {
			return fallbackPassthrough(painter, helper, fh, input0, input1, input2, input3, bounds);
		}

		try {
			if (upscaleMode == MODE_CAS) {
				if (!wantSharpen) {
					disposePoolTextures();
					if (!hasColorMatrix) {
						return super.process(painter, helper, input0, input1, input2, input3);
					}
					var passthroughSlot:Texture = helper.getTexture(1.0);
					renderPass(painter, fh, input0, passthroughSlot, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, true);
					return passthroughSlot;
				}
				var finalCasSlot:Texture = helper.getTexture(1.0);
				if (sizeMismatch && ensurePoolTexture(outPixW, outPixH)) {
					renderPass(painter, fh, input0, poolTexA, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, false);
					renderPass(painter, fh, poolTexA, finalCasSlot, bounds, SHADER_CAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
				} else {
					disposePoolTextures();
					renderPass(painter, fh, input0, finalCasSlot, bounds, SHADER_CAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
				}
				return finalCasSlot;
			}

			// MODE_FSR1: 1x EASU (when upscaling) / bilinear pre-pass (when SSAA downscaling) + at most 1 RCAS pass.
			if (needsUpscale) {
				var finalSlot:Texture = helper.getTexture(1.0);
				if (!wantSharpen || !ensurePoolTexture(outPixW, outPixH)) {
					disposePoolTextures();
					renderPass(painter, fh, input0, finalSlot, bounds, SHADER_EASU, TextureSmoothing.NONE, sharp01, hasColorMatrix);
					return finalSlot;
				}
				renderPass(painter, fh, input0, poolTexA, bounds, SHADER_EASU, TextureSmoothing.NONE, sharp01, false);
				renderPass(painter, fh, poolTexA, finalSlot, bounds, SHADER_RCAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
				return finalSlot;
			}

			if (needsDownscale) {
				if (!wantSharpen) {
					disposePoolTextures();
					if (!hasColorMatrix) {
						return super.process(painter, helper, input0, input1, input2, input3);
					}
					var downSlot:Texture = helper.getTexture(1.0);
					renderPass(painter, fh, input0, downSlot, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, true);
					return downSlot;
				}
				var rcasDownSlot:Texture = helper.getTexture(1.0);
				if (ensurePoolTexture(outPixW, outPixH)) {
					renderPass(painter, fh, input0, poolTexA, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, false);
					renderPass(painter, fh, poolTexA, rcasDownSlot, bounds, SHADER_RCAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
				} else {
					renderPass(painter, fh, input0, rcasDownSlot, bounds, SHADER_RCAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
				}
				return rcasDownSlot;
			}

			disposePoolTextures();
			if (!wantSharpen) {
				if (!hasColorMatrix) {
					return super.process(painter, helper, input0, input1, input2, input3);
				}
				var passSlot:Texture = helper.getTexture(1.0);
				renderPass(painter, fh, input0, passSlot, bounds, SHADER_PASSTHROUGH, TextureSmoothing.BILINEAR, 0.0, true);
				return passSlot;
			}

			var rcasSlot:Texture = helper.getTexture(1.0);
			renderPass(painter, fh, input0, rcasSlot, bounds, SHADER_RCAS, TextureSmoothing.NONE, sharp01, hasColorMatrix);
			return rcasSlot;
		} catch (e:Dynamic) {
			shaderFallbackActive = true;
			if (!shaderFallbackLogged && logFn != null) {
				shaderFallbackLogged = true;
				var drv = (painter != null && painter.context != null && painter.context.driverInfo != null && painter.context.driverInfo.length > 0)
					? (" [" + painter.context.driverInfo + "]") : "";
				logFn("Upscaler shader failed" + drv + ", falling back to passthrough: " + Std.string(e));
			}
			return fallbackPassthrough(painter, helper, fh, input0, input1, input2, input3, bounds);
		}
	}

	function renderPass(painter:Painter, fh:FilterHelper, srcTex:Texture, dstTex:Texture, finalBounds:Rectangle,
			shaderKind:Int, smoothing:String, sharp01:Float, applyColorMat:Bool):Void {
		var projMat:Matrix3D;
		var drawBounds:Rectangle = null;
		var ctx:Context3D = painter.context;

		painter.pushState();
		try {
			if (dstTex != null) {
				// ConcreteTexture.width/height are already divided by scale; do not divide by scale again.
				MatrixUtil.createPerspectiveProjectionMatrix(0, 0, dstTex.root.width, dstTex.root.height, 0, 0, null, sProjMat);
				projMat = sProjMat;
				sPoolBounds.setTo(0, 0, dstTex.width, dstTex.height);
				drawBounds = sPoolBounds;
				painter.state.clipRect = null;
				painter.state.setRenderTarget(dstTex, true, 0);
				painter.state.projectionMatrix3D = projMat;
				painter.state.blendMode = BlendMode.NONE;
				painter.state.culling = "none";
				DisplayScaleManager.syncContextRenderTarget(painter);
				painter.clear(0, 0);
			} else {
				drawBounds = finalBounds;
				projMat = fh != null ? fh.projectionMatrix3D : sProjMat;
				if (fh != null) {
					if (painter.state.renderTarget != fh.renderTarget) {
						painter.state.renderTarget = fh.renderTarget;
					}
					painter.state.clipRect = fh.clipRect;
				} else {
					painter.state.renderTarget = null;
				}
				painter.state.projectionMatrix3D = projMat;
				painter.state.blendMode = BlendMode.NORMAL;
				painter.state.culling = "none";
				DisplayScaleManager.syncContextRenderTarget(painter);
			}

			if (ctx != null) {
				ctx.setColorMask(true, true, true, true);
				ctx.setDepthTest(false, cast 0); // Context3DCompareMode.ALWAYS
				var cmp = (dstTex != null || painter.stencilReferenceValue == 127) ? 0 : 1; // 0=ALWAYS, 1=EQUAL (StarlingWorldCut)
				ctx.setStencilActions(cast 2, cast cmp, cast 5, cast 5, cast 5);
			}

			painter.prepareToDraw();
			DisplayScaleManager.syncContextRenderTarget(painter);
			painter.drawCount += 1;

			srcTex.setupVertexPositions(worldVerts, 0, "position", drawBounds);
			srcTex.setupTextureCoordinates(worldVerts);

			var eff = effectForShader(shaderKind);
			eff.configurePass(srcTex, worldVerts, smoothing, shaderKind, sharp01, applyColorMat ? colorMatrixData : null);
			eff.mvpMatrix3D = projMat;
			eff.uploadVertexData(worldVerts);
			if (!eff.indicesUploaded) {
				eff.uploadIndexData(worldIndices);
				eff.indicesUploaded = true;
			}
			eff.render(0, worldIndices.numTriangles);
		} catch (e:Dynamic) {
			painter.popState();
			throw e;
		}
		painter.popState();
	}
}

private class WorldUpscaleEffect extends FilterEffect {
	static var sPt0:Point = new Point();
	static var sPt1:Point = new Point();

	public var indicesUploaded:Bool = false;

	var shaderKind:Int = WorldUpscaleFilter.SHADER_PASSTHROUGH;
	var useColorMatrix:Bool = false;
	var paramsVec:Dynamic;
	var cachedPrograms:Map<Int, Program> = new Map<Int, Program>();

	public function new(fixedKind:Int) {
		super();
		shaderKind = fixedKind;
		programBaseName = "mods.display_tweaks.UpscaleEffect_" + fixedKind;
		var initArr:Array<Float> = [];
		for (_ in 0...76) {
			initArr.push(0.0);
		}
		var fvCls = Type.resolveClass("openfl._Vector.FloatVector");
		if (fvCls != null) {
			paramsVec = Type.createInstance(fvCls, [0, false, initArr, false]);
			// Initialize static shader constants once.
			// fc2: common scalars [0.0, 0.5, 1.0, 2.0]
			setVec4(2, 0.0, 0.5, 1.0, 2.0);
			// fc3: AMD perceptual luma weights + epsilon [0.25, 0.5, 0.25, 1/32768]
			setVec4(3, 0.25, 0.5, 0.25, 0.000030517578125);
			// fc6..fc11: SIMD 4-tap offset pairs for EASU 12-tap cross (b,c,e,f), (g,h,i,j), (k,l,n,o)
			setVec4(6, 0.0, 1.0, -1.0, 0.0);
			setVec4(7, -1.0, -1.0, 0.0, 0.0);
			setVec4(8, 1.0, 2.0, -1.0, 0.0);
			setVec4(9, 0.0, 0.0, 1.0, 1.0);
			setVec4(10, 1.0, 2.0, 0.0, 1.0);
			setVec4(11, 1.0, 1.0, 2.0, 2.0);
			// fc12: unit vector for dp4 sums
			setVec4(12, 1.0, 1.0, 1.0, 1.0);
			// fc18: MIN_COLOR clamp for un-premultiplied ColorMatrix safety
			setVec4(18, 0.0, 0.0, 0.0, 0.0001);
		}
	}

	public function resetProgramCache():Void {
		if (cachedPrograms != null) {
			cachedPrograms = new Map<Int, Program>();
		}
		indicesUploaded = false;
		purgeBuffers();
	}

	inline function setVec4(regIndex:Int, x:Float, y:Float, z:Float, w:Float):Void {
		var base = regIndex * 4;
		paramsVec.set(base, x);
		paramsVec.set(base + 1, y);
		paramsVec.set(base + 2, z);
		paramsVec.set(base + 3, w);
	}

	public function configurePass(tex:Texture, verts:VertexData, smoothing:String, kind:Int, sharp01:Float, colorMat:Null<Array<Float>>):Void {
		texture = tex;
		textureSmoothing = smoothing;
		shaderKind = kind;
		useColorMatrix = (colorMat != null && colorMat.length >= 20);
		if (paramsVec == null) {
			return;
		}

		if (useColorMatrix) {
			// fc13..fc16: 4x4 RGB color matrix rows, fc17: scaled bias (m[4,9,14,19] / 255)
			setVec4(13, colorMat[0], colorMat[1], colorMat[2], colorMat[3]);
			setVec4(14, colorMat[5], colorMat[6], colorMat[7], colorMat[8]);
			setVec4(15, colorMat[10], colorMat[11], colorMat[12], colorMat[13]);
			setVec4(16, colorMat[15], colorMat[16], colorMat[17], colorMat[18]);
			setVec4(17, colorMat[4] / 255.0, colorMat[9] / 255.0, colorMat[14] / 255.0, colorMat[19] / 255.0);
		}

		if (kind == WorldUpscaleFilter.SHADER_PASSTHROUGH) {
			return;
		}

		var natW = tex != null && tex.root != null && tex.root.nativeWidth > 0 ? tex.root.nativeWidth : 1920;
		var natH = tex != null && tex.root != null && tex.root.nativeHeight > 0 ? tex.root.nativeHeight : 1080;
		var invW = 1.0 / natW;
		var invH = 1.0 / natH;

		verts.getPoint(0, "texCoords", sPt0);
		verts.getPoint(3, "texCoords", sPt1);
		var uMin = Math.min(sPt0.x, sPt1.x) + 0.5 * invW;
		var vMin = Math.min(sPt0.y, sPt1.y) + 0.5 * invH;
		var uMax = Math.max(sPt0.x, sPt1.x) - 0.5 * invW;
		var vMax = Math.max(sPt0.y, sPt1.y) - 0.5 * invH;
		if (uMax < uMin) {
			uMax = uMin;
		}
		if (vMax < vMin) {
			vMax = vMin;
		}

		// fc0: [invRootW, invRootH, rootW, rootH]
		setVec4(0, invW, invH, natW * 1.0, natH * 1.0);
		// fc1: clamped texel-center UV bounds [uMin, vMin, uMax, vMax]
		setVec4(1, uMin, vMin, uMax, vMax);
		// fc4: texel step vectors [+invW, +invH, -invW, -invH]
		setVec4(4, invW, invH, -invW, -invH);

		if (kind == WorldUpscaleFilter.SHADER_EASU) {
			// fc5: FsrEasuTapF polynomial & anisotropy constants [2/5, 25/16, 9/16, 0.29]
			setVec4(5, 0.4, 1.5625, 0.5625, 0.29);
		} else if (kind == WorldUpscaleFilter.SHADER_RCAS) {
			// fc5: FsrRcasF [sharpScale, FSR_RCAS_LIMIT (0.1875), -0.5, 4.0]
			setVec4(5, sharp01, 0.1875, -0.5, 4.0);
		} else {
			// fc5: FfxCas [casNegPeak (-0.20 * sharp01), 0.0, -0.5, 4.0]
			setVec4(5, -0.20 * sharp01, 0.0, -0.5, 4.0);
		}
	}

	override function get_programVariantName():UInt {
		var baseBits:UInt = super.get_programVariantName();
		var modeBits:UInt = ((shaderKind & 0xF) << 8)
			| ((useColorMatrix ? 1 : 0) << 12)
			| ((textureSmoothing == TextureSmoothing.NONE ? 0 : 1) << 13);
		return baseBits | modeBits;
	}

	function sampleClamped(destReg:String, uvReg:String):String {
		return "max ft23.xy, " + uvReg + ".xy, fc1.xy\n"
			+ "min ft23.xy, ft23.xy, fc1.zw\n"
			+ RenderUtil.createAGALTexOperation(destReg, "ft23", 0, texture, true, destReg) + "\n";
	}

	function appendColorMatrix(lines:Array<String>, reg:String):Void {
		lines.push("max " + reg + ", " + reg + ", fc18");
		lines.push("div " + reg + ".xyz, " + reg + ".xyz, " + reg + ".www");
		lines.push("m44 " + reg + ", " + reg + ", fc13");
		lines.push("add " + reg + ", " + reg + ", fc17");
		lines.push("sat " + reg + ", " + reg);
		lines.push("mul " + reg + ".xyz, " + reg + ".xyz, " + reg + ".www");
	}

	override public function dispose() {
		cachedPrograms = null;
		indicesUploaded = false;
		super.dispose();
	}

	override function createProgram():Program {
		if (texture == null || (shaderKind == WorldUpscaleFilter.SHADER_PASSTHROUGH && !useColorMatrix)) {
			return super.createProgram();
		}
		var cacheKey:Int = cast get_programVariantName();
		if (cachedPrograms != null) {
			var existing = cachedPrograms.get(cacheKey);
			if (existing != null) {
				return existing;
			}
		}
		var vert = [
			"m44 op, va0, vc0",
			"mov v0, va1"
		].join("\n");
		var frag = switch (shaderKind) {
			case WorldUpscaleFilter.SHADER_EASU: buildEasuFragment();
			case WorldUpscaleFilter.SHADER_RCAS: buildRcasFragment();
			case WorldUpscaleFilter.SHADER_CAS: buildCasFragment();
			default: buildPassthroughColorFragment();
		};
		var prog = Program.fromSource(vert, frag, 2);
		if (cachedPrograms != null && prog != null) {
			cachedPrograms.set(cacheKey, prog);
		}
		return prog;
	}

	function buildPassthroughColorFragment():String {
		var lines:Array<String> = [
			RenderUtil.createAGALTexOperation("ft0", "v0", 0, texture, true, "ft0")
		];
		if (useColorMatrix) {
			appendColorMatrix(lines, "ft0");
		}
		lines.push("mov oc, ft0");
		return lines.join("\n");
	}

	function appendEasuBatch(lines:Array<String>, dxConst:String, dyConst:String, r0:String, r1:String, r2:String, r3:String):Void {
		// Vectorized FsrEasuTapF across 4 taps at once using ft13..ft17, accumulating into ft12.
		lines.push("sub ft13, " + dxConst + ", ft21.xxxx");
		lines.push("sub ft14, " + dyConst + ", ft21.yyyy");
		lines.push("mul ft15, ft13, ft24.xxxx");
		lines.push("mul ft16, ft14, ft24.yyyy");
		lines.push("add ft15, ft15, ft16");
		lines.push("mul ft15, ft15, ft25.xxxx");
		lines.push("mul ft16, ft13, ft24.wwww");
		lines.push("mul ft17, ft14, ft24.xxxx");
		lines.push("add ft16, ft16, ft17");
		lines.push("mul ft16, ft16, ft25.yyyy");
		lines.push("mul ft15, ft15, ft15");
		lines.push("mul ft16, ft16, ft16");
		lines.push("add ft15, ft15, ft16");
		lines.push("min ft15, ft15, ft25.wwww");
		// wB = 1.5625 * (0.4 * d2 - 1)^2 - 0.5625
		lines.push("mul ft16, ft15, fc5.xxxx");
		lines.push("sub ft16, ft16, fc2.zzzz");
		lines.push("mul ft16, ft16, ft16");
		lines.push("mul ft16, ft16, fc5.yyyy");
		lines.push("sub ft16, ft16, fc5.zzzz");
		// wA = (lob * d2 - 1)^2; w = wB * wA
		lines.push("mul ft17, ft15, ft25.zzzz");
		lines.push("sub ft17, ft17, fc2.zzzz");
		lines.push("mul ft17, ft17, ft17");
		lines.push("mul ft15, ft16, ft17");
		// Accumulate RGB * w into ft12.xyz and sum(w) into ft12.w
		lines.push("mul ft16.xyz, " + r0 + ".xyz, ft15.xxx");
		lines.push("add ft12.xyz, ft12.xyz, ft16.xyz");
		lines.push("mul ft16.xyz, " + r1 + ".xyz, ft15.yyy");
		lines.push("add ft12.xyz, ft12.xyz, ft16.xyz");
		lines.push("mul ft16.xyz, " + r2 + ".xyz, ft15.zzz");
		lines.push("add ft12.xyz, ft12.xyz, ft16.xyz");
		lines.push("mul ft16.xyz, " + r3 + ".xyz, ft15.www");
		lines.push("add ft12.xyz, ft12.xyz, ft16.xyz");
		lines.push("dp4 ft16.x, ft15, fc12");
		lines.push("add ft12.w, ft12.w, ft16.x");
	}

	function buildEasuFragment():String {
		var lines:Array<String> = [
			// Snap to 2x2 cell origin f(0,0): pp = v0 * rootSize - 0.5, fp = frc(pp), tc = (floor(pp) + 0.5) * invRootSize
			"mul ft20.xy, v0.xy, fc0.zw",
			"sub ft20.xy, ft20.xy, fc2.yy",
			"frc ft21.xy, ft20.xy",
			"sub ft20.xy, ft20.xy, ft21.xy",
			"add ft20.xy, ft20.xy, fc2.yy",
			"mul ft22.xy, ft20.xy, fc0.xy",
			// 2x step helper in ft19.xy = (2*invW, 2*invH)
			"mul ft19.xy, fc4.xy, fc2.ww",
			// Load 12-tap cross (b, c / e, f, g, h / i, j, k, l / n, o) into ft0..ft11
			// b(0,-1) -> ft0
			"mov ft20.x, ft22.x",
			"add ft20.y, ft22.y, fc4.w",
			sampleClamped("ft0", "ft20"),
			// c(+1,-1) -> ft1
			"add ft20.x, ft22.x, fc4.x",
			"add ft20.y, ft22.y, fc4.w",
			sampleClamped("ft1", "ft20"),
			// e(-1,0) -> ft2
			"add ft20.x, ft22.x, fc4.z",
			"mov ft20.y, ft22.y",
			sampleClamped("ft2", "ft20"),
			// f(0,0) -> ft3
			sampleClamped("ft3", "ft22"),
			// g(+1,0) -> ft4
			"add ft20.x, ft22.x, fc4.x",
			"mov ft20.y, ft22.y",
			sampleClamped("ft4", "ft20"),
			// h(+2,0) -> ft5
			"add ft20.x, ft22.x, ft19.x",
			"mov ft20.y, ft22.y",
			sampleClamped("ft5", "ft20"),
			// i(-1,+1) -> ft6
			"add ft20.x, ft22.x, fc4.z",
			"add ft20.y, ft22.y, fc4.y",
			sampleClamped("ft6", "ft20"),
			// j(0,+1) -> ft7
			"mov ft20.x, ft22.x",
			"add ft20.y, ft22.y, fc4.y",
			sampleClamped("ft7", "ft20"),
			// k(+1,+1) -> ft8
			"add ft20.x, ft22.x, fc4.x",
			"add ft20.y, ft22.y, fc4.y",
			sampleClamped("ft8", "ft20"),
			// l(+2,+1) -> ft9
			"add ft20.x, ft22.x, ft19.x",
			"add ft20.y, ft22.y, fc4.y",
			sampleClamped("ft9", "ft20"),
			// n(0,+2) -> ft10
			"mov ft20.x, ft22.x",
			"add ft20.y, ft22.y, ft19.y",
			sampleClamped("ft10", "ft20"),
			// o(+1,+2) -> ft11
			"add ft20.x, ft22.x, fc4.x",
			"add ft20.y, ft22.y, ft19.y",
			sampleClamped("ft11", "ft20"),
			// 12 perceptual luminances into ft13=(b,c,e,f), ft14=(g,h,i,j), ft15=(k,l,n,o)
			"dp3 ft13.x, ft0.xyz, fc3.xyz",
			"dp3 ft13.y, ft1.xyz, fc3.xyz",
			"dp3 ft13.z, ft2.xyz, fc3.xyz",
			"dp3 ft13.w, ft3.xyz, fc3.xyz",
			"dp3 ft14.x, ft4.xyz, fc3.xyz",
			"dp3 ft14.y, ft5.xyz, fc3.xyz",
			"dp3 ft14.z, ft6.xyz, fc3.xyz",
			"dp3 ft14.w, ft7.xyz, fc3.xyz",
			"dp3 ft15.x, ft8.xyz, fc3.xyz",
			"dp3 ft15.y, ft9.xyz, fc3.xyz",
			"dp3 ft15.z, ft10.xyz, fc3.xyz",
			"dp3 ft15.w, ft11.xyz, fc3.xyz",
			// Pack 4 cell quadrants [f,g,j,k] neighbors simultaneously (SIMD FsrEasuSetF):
			// C = [lf, lg, lj, lk] -> ft16
			"mov ft16.x, ft13.w",
			"mov ft16.y, ft14.x",
			"mov ft16.z, ft14.w",
			"mov ft16.w, ft15.x",
			// W = [le, lf, li, lj] -> ft17
			"mov ft17.x, ft13.z",
			"mov ft17.y, ft13.w",
			"mov ft17.z, ft14.z",
			"mov ft17.w, ft14.w",
			// E = [lg, lh, lk, ll] -> ft18
			"mov ft18.x, ft14.x",
			"mov ft18.y, ft14.y",
			"mov ft18.z, ft15.x",
			"mov ft18.w, ft15.y",
			// N = [lb, lc, lf, lg] -> ft19
			"mov ft19.x, ft13.x",
			"mov ft19.y, ft13.y",
			"mov ft19.z, ft13.w",
			"mov ft19.w, ft14.x",
			// S = [lj, lk, ln, lo] -> ft20
			"mov ft20.x, ft14.w",
			"mov ft20.y, ft15.x",
			"mov ft20.z, ft15.z",
			"mov ft20.w, ft15.w",
			// Bilinear cell weights w4 -> ft22 = [(1-fx)(1-fy), fx(1-fy), (1-fx)fy, fx*fy]
			"sub ft23.xy, fc2.zz, ft21.xy",
			"mul ft22.x, ft23.x, ft23.y",
			"mul ft22.y, ft21.x, ft23.y",
			"mul ft22.z, ft23.x, ft21.y",
			"mul ft22.w, ft21.x, ft21.y",
			// Horizontal FsrEasuSetF across all 4 quadrants: dirX = E - W
			"sub ft23, ft18, ft17",
			"dp4 ft24.x, ft23, ft22",
			"sub ft25, ft16, ft17",
			"abs ft25, ft25",
			"sub ft17, ft18, ft16",
			"abs ft17, ft17",
			"max ft17, ft17, ft25",
			"max ft17, ft17, fc3.wwww",
			"abs ft23, ft23",
			"div ft23, ft23, ft17",
			"sat ft23, ft23",
			"mul ft23, ft23, ft23",
			// Vertical FsrEasuSetF across all 4 quadrants: dirY = S - N
			"sub ft17, ft20, ft19",
			"dp4 ft24.y, ft17, ft22",
			"sub ft25, ft16, ft19",
			"abs ft25, ft25",
			"sub ft18, ft20, ft16",
			"abs ft18, ft18",
			"max ft18, ft18, ft25",
			"max ft18, ft18, fc3.wwww",
			"abs ft17, ft17",
			"div ft17, ft17, ft18",
			"sat ft17, ft17",
			"mul ft17, ft17, ft17",
			// Combined edge coherence len2 = (dot(lenX + lenY, w4) * 0.5)^2 -> ft24.z
			"add ft23, ft23, ft17",
			"dp4 ft24.z, ft23, ft22",
			"mul ft24.z, ft24.z, fc2.y",
			"mul ft24.z, ft24.z, ft24.z",
			// Normalize gradient dir -> (dir.x, dir.y, len2, -dir.y) with branchless zero guard
			"mul ft13.x, ft24.x, ft24.x",
			"mul ft13.y, ft24.y, ft24.y",
			"add ft13.z, ft13.x, ft13.y",
			"sge ft13.w, ft13.zzzz, fc3.wwww",
			"max ft13.z, ft13.z, fc3.w",
			"rsq ft13.z, ft13.z",
			"mul ft24.xy, ft24.xy, ft13.zz",
			"mul ft24.xy, ft24.xy, ft13.ww",
			"sub ft14.x, fc2.z, ft13.w",
			"add ft24.x, ft24.x, ft14.x",
			"mul ft24.z, ft24.z, ft13.w",
			"neg ft24.w, ft24.y",
			// Anisotropic ellipse parameters ft25 = (lenX, lenY, lob, clp)
			"abs ft13.xy, ft24.xy",
			"max ft13.x, ft13.x, ft13.y",
			"rcp ft13.x, ft13.x",
			"sub ft13.x, ft13.x, fc2.z",
			"mul ft13.x, ft13.x, ft24.z",
			"add ft25.x, fc2.z, ft13.x",
			"mul ft13.y, fc2.y, ft24.z",
			"sub ft25.y, fc2.z, ft13.y",
			"mul ft13.z, fc5.w, ft24.z",
			"sub ft25.z, fc2.y, ft13.z",
			"rcp ft25.w, ft25.z",
			// Zero accumulator ft12 = (aC.rgb, aW) and apply all 12 directional Lanczos2 taps
			"mov ft12, fc2.xxxx"
		];

		appendEasuBatch(lines, "fc6", "fc7", "ft0", "ft1", "ft2", "ft3");
		appendEasuBatch(lines, "fc8", "fc9", "ft4", "ft5", "ft6", "ft7");
		appendEasuBatch(lines, "fc10", "fc11", "ft8", "ft9", "ft10", "ft11");

		// Normalize color & clamp strictly inside 2x2 ring envelope min4/max4 (f,g,j,k = ft3,ft4,ft7,ft8)
		lines.push("max ft12.w, ft12.w, fc3.w");
		lines.push("div ft12.xyz, ft12.xyz, ft12.www");
		lines.push("min ft13.xyz, ft3.xyz, ft4.xyz");
		lines.push("min ft13.xyz, ft13.xyz, ft7.xyz");
		lines.push("min ft13.xyz, ft13.xyz, ft8.xyz");
		lines.push("max ft14.xyz, ft3.xyz, ft4.xyz");
		lines.push("max ft14.xyz, ft14.xyz, ft7.xyz");
		lines.push("max ft14.xyz, ft14.xyz, ft8.xyz");
		lines.push("max ft12.xyz, ft12.xyz, ft13.xyz");
		lines.push("min ft12.xyz, ft12.xyz, ft14.xyz");
		// Smooth bilinear alpha across central 2x2 using ft22 bilinear weights
		lines.push("mov ft15.x, ft3.w");
		lines.push("mov ft15.y, ft4.w");
		lines.push("mov ft15.z, ft7.w");
		lines.push("mov ft15.w, ft8.w");
		lines.push("dp4 ft12.w, ft15, ft22");
		lines.push("sat ft12, ft12");
		lines.push("min ft12.xyz, ft12.xyz, ft12.www");
		if (useColorMatrix) {
			appendColorMatrix(lines, "ft12");
		}
		lines.push("mov oc, ft12");
		return lines.join("\n");
	}

	function buildRcasFragment():String {
		var lines:Array<String> = [
			// Snap to exact discrete texel center before loading 5-tap cross (e, b, d, f, h)
			"mul ft20.xy, v0.xy, fc0.zw",
			"frc ft21.xy, ft20.xy",
			"sub ft20.xy, ft20.xy, ft21.xy",
			"add ft20.xy, ft20.xy, fc2.yy",
			"mul ft20.xy, ft20.xy, fc0.xy",
			sampleClamped("ft0", "ft20"),
			// b = N(0, -1) -> ft1
			"mov ft21.x, ft20.x",
			"add ft21.y, ft20.y, fc4.w",
			sampleClamped("ft1", "ft21"),
			// d = W(-1, 0) -> ft2
			"add ft21.x, ft20.x, fc4.z",
			"mov ft21.y, ft20.y",
			sampleClamped("ft2", "ft21"),
			// f = E(+1, 0) -> ft3
			"add ft21.x, ft20.x, fc4.x",
			"mov ft21.y, ft20.y",
			sampleClamped("ft3", "ft21"),
			// h = S(0, +1) -> ft4
			"mov ft21.x, ft20.x",
			"add ft21.y, ft20.y, fc4.y",
			sampleClamped("ft4", "ft21"),
			// Perceptual luminances -> ft5=(bL,dL,fL,hL), ft6.x=eL
			"dp3 ft5.x, ft1.xyz, fc3.xyz",
			"dp3 ft5.y, ft2.xyz, fc3.xyz",
			"dp3 ft5.z, ft3.xyz, fc3.xyz",
			"dp3 ft5.w, ft4.xyz, fc3.xyz",
			"dp3 ft6.x, ft0.xyz, fc3.xyz",
			// Noise suppression factor nz = 1.0 - 0.5 * sat(|0.25*(b+d+f+h) - e| / range)
			"dp4 ft6.y, ft5, fc3.xxxx",
			"sub ft6.y, ft6.y, ft6.x",
			"max ft6.z, ft5.x, ft5.y",
			"max ft6.z, ft6.z, ft5.z",
			"max ft6.z, ft6.z, ft5.w",
			"max ft6.z, ft6.z, ft6.x",
			"min ft6.w, ft5.x, ft5.y",
			"min ft6.w, ft6.w, ft5.z",
			"min ft6.w, ft6.w, ft5.w",
			"min ft6.w, ft6.w, ft6.x",
			"sub ft6.z, ft6.z, ft6.w",
			"max ft6.z, ft6.z, fc3.w",
			"abs ft6.y, ft6.y",
			"div ft6.y, ft6.y, ft6.z",
			"sat ft6.y, ft6.y",
			"mul ft6.y, ft6.y, fc5.z",
			"add ft6.y, ft6.y, fc2.z",
			// Cross min4/max4 across (b, d, f, h)
			"min ft7.xyz, ft1.xyz, ft2.xyz",
			"min ft7.xyz, ft7.xyz, ft3.xyz",
			"min ft7.xyz, ft7.xyz, ft4.xyz",
			"max ft8.xyz, ft1.xyz, ft2.xyz",
			"max ft8.xyz, ft8.xyz, ft3.xyz",
			"max ft8.xyz, ft8.xyz, ft4.xyz",
			// hitMin = min(mn4, e) / max(4 * mx4, eps)
			"min ft9.xyz, ft7.xyz, ft0.xyz",
			"mul ft10.xyz, ft8.xyz, fc5.www",
			"max ft10.xyz, ft10.xyz, fc3.www",
			"div ft9.xyz, ft9.xyz, ft10.xyz",
			"neg ft9.xyz, ft9.xyz",
			// hitMax = (1 - max(mx4, e)) / min(4 * mn4 - 4, -eps)
			"max ft10.xyz, ft8.xyz, ft0.xyz",
			"sub ft10.xyz, fc2.zzz, ft10.xyz",
			"mul ft11.xyz, ft7.xyz, fc5.www",
			"sub ft11.xyz, ft11.xyz, fc5.www",
			"neg ft12.x, fc3.w",
			"min ft11.xyz, ft11.xyz, ft12.xxx",
			"div ft10.xyz, ft10.xyz, ft11.xyz",
			// Most conservative negative lobe across RGB channels, clamped to [-FSR_RCAS_LIMIT, 0], then scaled by nz * sharpScale
			"max ft9.xyz, ft9.xyz, ft10.xyz",
			"max ft9.x, ft9.x, ft9.y",
			"max ft9.x, ft9.x, ft9.z",
			"neg ft10.x, fc5.y",
			"max ft9.x, ft9.x, ft10.x",
			"min ft9.x, ft9.x, fc2.x",
			"mul ft9.x, ft9.x, ft6.y",
			"mul ft9.x, ft9.x, fc5.x",
			// Resolve: (e + lobe * (b + d + f + h)) / (1 + 4 * lobe)
			"add ft10.xyz, ft1.xyz, ft2.xyz",
			"add ft10.xyz, ft10.xyz, ft3.xyz",
			"add ft10.xyz, ft10.xyz, ft4.xyz",
			"mul ft10.xyz, ft10.xyz, ft9.xxx",
			"add ft10.xyz, ft10.xyz, ft0.xyz",
			"mul ft11.x, ft9.x, fc5.w",
			"add ft11.x, ft11.x, fc2.z",
			"div ft10.xyz, ft10.xyz, ft11.xxx",
			"sat ft10.xyz, ft10.xyz",
			"mov ft10.w, ft0.w",
			"min ft10.xyz, ft10.xyz, ft10.www"
		];
		if (useColorMatrix) {
			appendColorMatrix(lines, "ft10");
		}
		lines.push("mov oc, ft10");
		return lines.join("\n");
	}

	function buildCasFragment():String {
		var lines:Array<String> = [
			// Snap to exact discrete texel center before loading 3x3 neighborhood
			"mul ft20.xy, v0.xy, fc0.zw",
			"frc ft21.xy, ft20.xy",
			"sub ft20.xy, ft20.xy, ft21.xy",
			"add ft20.xy, ft20.xy, fc2.yy",
			"mul ft20.xy, ft20.xy, fc0.xy",
			// e(0, 0) -> ft0
			sampleClamped("ft0", "ft20"),
			// b(0, -1) -> ft1
			"mov ft21.x, ft20.x",
			"add ft21.y, ft20.y, fc4.w",
			sampleClamped("ft1", "ft21"),
			// d(-1, 0) -> ft2
			"add ft21.x, ft20.x, fc4.z",
			"mov ft21.y, ft20.y",
			sampleClamped("ft2", "ft21"),
			// f(+1, 0) -> ft3
			"add ft21.x, ft20.x, fc4.x",
			"mov ft21.y, ft20.y",
			sampleClamped("ft3", "ft21"),
			// h(0, +1) -> ft4
			"mov ft21.x, ft20.x",
			"add ft21.y, ft20.y, fc4.y",
			sampleClamped("ft4", "ft21"),
			// a(-1, -1) -> ft5
			"add ft21.x, ft20.x, fc4.z",
			"add ft21.y, ft20.y, fc4.w",
			sampleClamped("ft5", "ft21"),
			// c(+1, -1) -> ft6
			"add ft21.x, ft20.x, fc4.x",
			"add ft21.y, ft20.y, fc4.w",
			sampleClamped("ft6", "ft21"),
			// g(-1, +1) -> ft7
			"add ft21.x, ft20.x, fc4.z",
			"add ft21.y, ft20.y, fc4.y",
			sampleClamped("ft7", "ft21"),
			// i(+1, +1) -> ft8
			"add ft21.x, ft20.x, fc4.x",
			"add ft21.y, ft20.y, fc4.y",
			sampleClamped("ft8", "ft21"),
			// Cross 5-tap min/max (b, d, e, f, h)
			"min ft9.xyz, ft0.xyz, ft1.xyz",
			"min ft9.xyz, ft9.xyz, ft2.xyz",
			"min ft9.xyz, ft9.xyz, ft3.xyz",
			"min ft9.xyz, ft9.xyz, ft4.xyz",
			"max ft10.xyz, ft0.xyz, ft1.xyz",
			"max ft10.xyz, ft10.xyz, ft2.xyz",
			"max ft10.xyz, ft10.xyz, ft3.xyz",
			"max ft10.xyz, ft10.xyz, ft4.xyz",
			// Merge 4 corners (a, c, g, i) into 9-tap min/max
			"min ft11.xyz, ft9.xyz, ft5.xyz",
			"min ft11.xyz, ft11.xyz, ft6.xyz",
			"min ft11.xyz, ft11.xyz, ft7.xyz",
			"min ft11.xyz, ft11.xyz, ft8.xyz",
			"max ft12.xyz, ft10.xyz, ft5.xyz",
			"max ft12.xyz, ft12.xyz, ft6.xyz",
			"max ft12.xyz, ft12.xyz, ft7.xyz",
			"max ft12.xyz, ft12.xyz, ft8.xyz",
			// Softened ffx_cas.h envelope in [0, 2]
			"add ft9.xyz, ft9.xyz, ft11.xyz",
			"add ft10.xyz, ft10.xyz, ft12.xyz",
			// Contrast-adaptive headroom: sqrt(sat(min(mn, 2 - mx) / max(mx, eps))) * casNegPeak
			"sub ft11.xyz, fc2.www, ft10.xyz",
			"min ft11.xyz, ft9.xyz, ft11.xyz",
			"max ft12.xyz, ft10.xyz, fc3.www",
			"div ft11.xyz, ft11.xyz, ft12.xyz",
			"sat ft11.xyz, ft11.xyz",
			"sqt ft11.xyz, ft11.xyz",
			"mul ft11.xyz, ft11.xyz, fc5.xxx",
			// 5-tap resolve: ((b + d + f + h) * w + e) / (1 + 4 * w)
			"add ft12.xyz, ft1.xyz, ft2.xyz",
			"add ft12.xyz, ft12.xyz, ft3.xyz",
			"add ft12.xyz, ft12.xyz, ft4.xyz",
			"mul ft12.xyz, ft12.xyz, ft11.xyz",
			"add ft12.xyz, ft12.xyz, ft0.xyz",
			"mul ft13.xyz, ft11.xyz, fc5.www",
			"add ft13.xyz, ft13.xyz, fc2.zzz",
			"div ft12.xyz, ft12.xyz, ft13.xyz",
			"sat ft12.xyz, ft12.xyz",
			"mov ft12.w, ft0.w",
			"min ft12.xyz, ft12.xyz, ft12.www"
		];
		if (useColorMatrix) {
			appendColorMatrix(lines, "ft12");
		}
		lines.push("mov oc, ft12");
		return lines.join("\n");
	}

	override function beforeDraw(context:Context3D) {
		super.beforeDraw(context);
		if (texture == null || paramsVec == null) {
			return;
		}
		if (shaderKind == WorldUpscaleFilter.SHADER_PASSTHROUGH && !useColorMatrix) {
			return;
		}
		var regCount = useColorMatrix ? 19 : (shaderKind == WorldUpscaleFilter.SHADER_EASU ? 13 : 6);
		context.setProgramConstantsFromVector(cast 0, 0, cast paramsVec, regCount);
	}
}
