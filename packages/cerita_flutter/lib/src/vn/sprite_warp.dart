import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Where a character moves while standing (CE-13), painted over their sprite: red for hair that drifts, green for
/// cloth that drifts, blue for the shoulders and chest that rise with a breath. Black stays still. The map is read
/// at the size of the mesh that bends the sprite, so a small, blurred image is enough.
class MotionMap {
  /// Mesh vertices across and down the sprite.
  static const columns = 25, rows = 49;

  final Float32List hair, cloth, breath;
  const MotionMap._(this.hair, this.cloth, this.breath);

  static final _loaded = <String, Future<MotionMap?>>{};

  /// The map in [asset], read once per asset. Null if it can't be read: the character then stands still.
  static Future<MotionMap?> load(AssetBundle bundle, String asset) =>
      _loaded[asset] ??= _read(bundle, asset).catchError((Object _) => null);

  static Future<MotionMap?> _read(AssetBundle bundle, String asset) async {
    final data = await bundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: columns, targetHeight: rows);
    final image = (await codec.getNextFrame()).image;
    final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    image.dispose();
    codec.dispose();
    Float32List channel(int c) =>
        Float32List.fromList([for (var i = 0; i < columns * rows; i++) pixels[i * 4 + c] / 255]);
    return MotionMap._(channel(0), channel(1), channel(2));
  }

  /// How far the mesh vertex at [column] and [row] has moved in [pose], as fractions of the sprite's height. Up is
  /// negative.
  Offset shift(SpritePose pose, int column, int row) {
    final i = row * columns + column;
    final down = row / (rows - 1);
    final hair = pose.hair * sin(pose.hairPhase - pose.hairLag * down);
    final cloth = pose.cloth * sin(pose.clothPhase - pose.clothLag * down);
    return Offset(this.hair[i] * hair + this.cloth[i] * cloth, -breath[i] * pose.breath);
  }
}

/// How far each part has moved at one moment, as fractions of the sprite's height.
class SpritePose {
  /// Hair and cloth sideways at the top of the sprite. Lower down they lag a little behind, like a wave going down.
  final double hair, cloth;

  /// How much the hair and cloth lag per sprite height, in radians.
  final double hairLag, clothLag;

  /// The phase of the hair and cloth waves, in radians.
  final double hairPhase, clothPhase;

  /// How far the shoulders have risen.
  final double breath;

  const SpritePose({
    this.hair = 0,
    this.cloth = 0,
    this.hairLag = 0,
    this.clothLag = 0,
    this.hairPhase = 0,
    this.clothPhase = 0,
    this.breath = 0,
  });
}

/// One sprite image drawn bent by a [MotionMap] (CE-13). Lays out and fits like the plain [Image] it stands for:
/// contained and at the bottom of its box, as tall as the box.
class WarpedImage extends StatefulWidget {
  final ImageProvider image;
  final MotionMap map;
  final ValueListenable<SpritePose> pose;

  const WarpedImage({required this.image, required this.map, required this.pose, super.key});

  @override
  State<WarpedImage> createState() => _WarpedImageState();
}

class _WarpedImageState extends State<WarpedImage> {
  ImageStream? _stream;
  ImageInfo? _info;
  late final _listener = ImageStreamListener(
    (info, _) => setState(() {
      _info?.dispose();
      _info = info;
    }),
    // A missing image draws nothing, like the plain sprite's.
    onError: (_, _) {},
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(WarpedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _WarpedRawImage(image: _info?.image, scale: _info?.scale ?? 1, map: widget.map, pose: widget.pose);
}

class _WarpedRawImage extends LeafRenderObjectWidget {
  final ui.Image? image;
  final double scale;
  final MotionMap map;
  final ValueListenable<SpritePose> pose;

  const _WarpedRawImage({required this.image, required this.scale, required this.map, required this.pose});

  @override
  RenderWarpedImage createRenderObject(BuildContext context) =>
      RenderWarpedImage(image: image?.clone(), scale: scale, map: map, pose: pose);

  @override
  void updateRenderObject(BuildContext context, RenderWarpedImage renderObject) => renderObject
    ..image = image?.clone()
    ..scale = scale
    ..map = map
    ..pose = pose;

  @override
  void didUnmountRenderObject(RenderWarpedImage renderObject) => renderObject.image = null;
}

/// Two triangles for each cell of the mesh.
final _indices = Uint16List.fromList([
  for (var r = 0; r < MotionMap.rows - 1; r++)
    for (var c = 0; c < MotionMap.columns - 1; c++)
      for (final i in [0, 1, MotionMap.columns, 1, MotionMap.columns + 1, MotionMap.columns])
        r * MotionMap.columns + c + i,
]);

/// Sizes like [RenderImage] with an infinite height, and paints the image as a mesh bent by the [pose].
class RenderWarpedImage extends RenderImage {
  RenderWarpedImage({required super.image, required super.scale, required this._map, required this._pose})
    : super(height: double.infinity, fit: BoxFit.contain, alignment: Alignment.bottomCenter);

  MotionMap _map;
  set map(MotionMap value) {
    if (identical(value, _map)) return;
    _map = value;
    markNeedsPaint();
  }

  ValueListenable<SpritePose> _pose;
  set pose(ValueListenable<SpritePose> value) {
    if (identical(value, _pose)) return;
    if (attached) {
      _pose.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _pose = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _pose.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _pose.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final image = this.image;
    if (image == null || size.isEmpty) return;
    final source = Size(image.width / scale, image.height / scale);
    final fitted = applyBoxFit(BoxFit.contain, source, size);
    final rect = Alignment.bottomCenter.inscribe(fitted.destination, offset & size);
    const cols = MotionMap.columns, rows = MotionMap.rows;
    final positions = Float32List(cols * rows * 2);
    final textures = Float32List(cols * rows * 2);
    final pose = _pose.value;
    final h = rect.height;
    for (var r = 0; r < rows; r++) {
      final v = r / (rows - 1);
      for (var c = 0; c < cols; c++) {
        final u = c / (cols - 1);
        final i = r * cols + c;
        final moved = _map.shift(pose, c, r) * h;
        positions[i * 2] = rect.left + u * rect.width + moved.dx;
        positions[i * 2 + 1] = rect.top + v * h + moved.dy;
        textures[i * 2] = u * image.width;
        textures[i * 2 + 1] = v * image.height;
      }
    }
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: textures,
      indices: _indices,
    );
    final paint = Paint()
      ..shader = ImageShader(image, TileMode.clamp, TileMode.clamp, Matrix4.identity().storage)
      ..filterQuality = FilterQuality.medium;
    context.canvas.drawVertices(vertices, BlendMode.srcOver, paint);
    vertices.dispose();
  }
}
