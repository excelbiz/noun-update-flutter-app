import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/appearance.dart';
import '../core/green_glass.dart';
import '../core/profile_photo.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';

class AccountPhoto extends StatelessWidget {
  const AccountPhoto(
      {super.key,
      required this.photos,
      required this.name,
      this.size = 50,
      this.onTap,
      this.camera = false});
  final ProfilePhoto photos;
  final String name;
  final double size;
  final VoidCallback? onTap;
  final bool camera;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([photos,Appearance.instance]),
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final initials = name
            .trim()
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty)
            .take(2)
            .map((s) => String.fromCharCode(s.runes.first).toUpperCase())
            .join();
        final bytes = photos.bytes;
        final style=Appearance.instance.scholarStyle;
        final frame=style!=null?Color(style.frame):GreenGlass.of(context)?.jewel;
        final fallback = CircleAvatar(
            radius: size / 2,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: initials.isEmpty
                ? const Icon(Icons.person_outline)
                : Text(initials,
                    style: TextStyle(
                        fontWeight: FontWeight.w800, fontSize: size * .27)));
        final avatar = Container(
            width: size,
            height: size,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.surface,
                border: Border.all(color: frame??scheme.outlineVariant,width:frame==null?1:2),
                boxShadow: [
                  BoxShadow(
                      color: scheme.primary.withValues(alpha: .13),
                      blurRadius: 8,
                      offset: const Offset(0, 2))
                ]),
            child: ClipOval(
                child: bytes == null
                    ? fallback
                    : Image.memory(bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: false,
                        errorBuilder: (_, __, ___) => fallback)));
        return Semantics(
            label: 'Profile photo',
            button: onTap != null,
            child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onTap,
                    child: ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: 48, minHeight: 48),
                        child: Stack(alignment: Alignment.center, children: [
                          avatar,
                          if (camera && onTap != null)
                            Positioned(
                                right: 0,
                                bottom: 0,
                                child: DecoratedBox(
                                    decoration: BoxDecoration(
                                        color: const Color(0xff006931),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: scheme.surface, width: 1.5)),
                                    child: const Padding(
                                        padding: EdgeInsets.all(3),
                                        child: Icon(Icons.camera_alt_outlined,
                                            size: 11, color: Colors.white)))),
                        ])))));
      });
}

class EditStudentProfile extends StatelessWidget {
  const EditStudentProfile(
      {super.key,
      required this.name,
      required this.photos,
      required this.onEditDetails,
      required this.photoEnabled});
  final String name;
  final ProfilePhoto photos;
  final VoidCallback onEditDetails;
  final bool photoEnabled;

  @override
  Widget build(BuildContext context) => NuPage(
      title: 'Edit Profile',
      child: ListView(padding: const EdgeInsets.all(16), children: [
        GlassSurface(
            padding: const EdgeInsets.all(18),
            highlight: true,
            child: Column(children: [
              AccountPhoto(
                  photos: photos,
                  name: name,
                  size: 90,
                  camera: true,
                  onTap: photoEnabled
                      ? () => pushNu(
                          context, ProfilePhotoPage(photos: photos, name: name))
                      : null),
              const SizedBox(height: 10),
              Text(name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              TextButton.icon(
                  onPressed: photoEnabled
                      ? () => pushNu(
                          context, ProfilePhotoPage(photos: photos, name: name))
                      : null,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: const Text('Manage profile photo')),
              if (!photoEnabled)
                const Text(
                    'Photo uploads are not available on this server yet.',
                    textAlign: TextAlign.center),
            ])),
        const SizedBox(height: 10),
        GlassRow(
            icon: Icons.badge_outlined,
            title: 'Student details',
            subtitle: 'Programme, faculty, level and study centre',
            onTap: onEditDetails),
      ]));
}

class ProfilePhotoPage extends StatefulWidget {
  const ProfilePhotoPage({super.key, required this.photos, required this.name});
  final ProfilePhoto photos;
  final String name;
  @override
  State<ProfilePhotoPage> createState() => _ProfilePhotoPageState();
}

class _ProfilePhotoPageState extends State<ProfilePhotoPage> {
  final ImagePicker _picker = ImagePicker();
  bool _busy = false;
  String? _error;
  ImageSource? _lastSource;

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _lastSource = source;
    });
    ui.Image? decoded;
    try {
      final file = await _picker.pickImage(
          source: source,
          maxWidth: 1600,
          maxHeight: 1600,
          requestFullMetadata: false);
      if (file == null || !mounted) return;
      if (await file.length() > 24000000)
        throw const ApiException('Choose a photo smaller than 24 MB to edit.');
      decoded = await _preview(await file.readAsBytes());
      if (!mounted) return;
      final saved = await pushNu<bool>(
          context, _CropPhoto(image: decoded, photos: widget.photos));
      if (saved == true && mounted)
        nuMessage(context, 'Profile photo updated.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted)
        setState(() => _error =
            'Could not open this photo. Check camera or library access, or choose another photo.');
    } finally {
      decoded?.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Remove profile photo?'),
                content: const Text('Your initials will be shown instead.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Remove'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _lastSource = null;
    });
    try {
      await widget.photos.remove();
      if (mounted) nuMessage(context, 'Profile photo removed.');
    } catch (e) {
      if (mounted)
        setState(() => _error = e is ApiException
            ? e.message
            : 'Could not remove your photo. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
      title: 'Profile Photo',
      child: ListenableBuilder(
          listenable: widget.photos,
          builder: (context, _) =>
              ListView(padding: const EdgeInsets.all(16), children: [
                GlassSurface(
                    highlight: true,
                    padding: const EdgeInsets.all(18),
                    child: Column(children: [
                      AccountPhoto(
                          photos: widget.photos, name: widget.name, size: 112),
                      const SizedBox(height: 10),
                      Text(
                          widget.photos.bytes == null
                              ? 'Add a profile photo'
                              : 'Change profile picture',
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 4),
                      const Text(
                          'Your photo is cropped and compressed before upload. It is visible only to your signed-in account.',
                          textAlign: TextAlign.center),
                    ])),
                const SizedBox(height: 12),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  AsyncError(
                      _error!,
                      () => _lastSource == null
                          ? _remove()
                          : _pick(_lastSource!)),
                if (widget.photos.bytes != null)
                  GlassRow(
                      icon: Icons.photo_outlined,
                      title: 'View profile picture',
                      onTap: _busy
                          ? null
                          : () => showDialog<void>(
                              context: context,
                              builder: (context) => AlertDialog(
                                      title: const Text('Profile picture'),
                                      content: AccountPhoto(
                                          photos: widget.photos,
                                          name: widget.name,
                                          size: 220),
                                      actions: [
                                        TextButton(
                                            onPressed: () =>
                                                Navigator.pop(context),
                                            child: const Text('Close'))
                                      ]))),
                GlassRow(
                    icon: Icons.camera_alt_outlined,
                    title: 'Take photo',
                    onTap: _busy ? null : () => _pick(ImageSource.camera)),
                GlassRow(
                    icon: Icons.photo_library_outlined,
                    title: 'Choose from gallery',
                    onTap: _busy ? null : () => _pick(ImageSource.gallery)),
                if (widget.photos.bytes != null)
                  GlassRow(
                      icon: Icons.delete_outline,
                      title: 'Remove profile picture',
                      tone: Theme.of(context).colorScheme.error,
                      onTap: _busy ? null : _remove),
              ])));
}

Future<ui.Image> _preview(Uint8List bytes) async {
  bool at(int offset, List<int> signature) =>
      bytes.length >= offset + signature.length &&
      List.generate(signature.length, (i) => bytes[offset + i] == signature[i])
          .every((v) => v);
  // A HEIF container is allowed when the OS picker/decoder supports it.
  if (!at(0, [255, 216]) &&
      !at(0, [137, 80, 78, 71, 13, 10, 26, 10]) &&
      !(at(0, [82, 73, 70, 70]) && at(8, [87, 69, 66, 80])) &&
      !at(4, [102, 116, 121, 112])) {
    throw const ApiException(
        'Choose a JPEG, PNG, WebP or supported HEIF photo.');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? desc;
  ui.Codec? codec;
  try {
    desc = await ui.ImageDescriptor.encoded(buffer);
    final longest = math.max(desc.width, desc.height);
    final shortest = math.min(desc.width, desc.height);
    if (shortest <= 0 || longest * shortest > 64000000)
      throw const ApiException('Choose a smaller photo.');
    final target = math.min(1280, longest);
    codec = await desc.instantiateCodec(
        targetWidth: math.max(1, (desc.width * target / longest).round()),
        targetHeight: math.max(1, (desc.height * target / longest).round()));
    if (codec.frameCount != 1)
      throw const ApiException(
          'Choose a still photo rather than an animated image.');
    return (await codec.getNextFrame()).image;
  } on ApiException {
    rethrow;
  } catch (_) {
    throw const ApiException(
        'This photo format could not be read on your device. Try a JPEG, PNG or WebP.');
  } finally {
    codec?.dispose();
    desc?.dispose();
    buffer.dispose();
  }
}

@visibleForTesting
Rect squarePhotoCrop(
    int imageWidth, int imageHeight, double zoom, Offset centre) {
  final side = math.min(imageWidth, imageHeight) / zoom.clamp(1.0, 3.0);
  final half = side / 2;
  return Rect.fromCenter(
      center: Offset(centre.dx.clamp(half, imageWidth - half).toDouble(),
          centre.dy.clamp(half, imageHeight - half).toDouble()),
      width: side,
      height: side);
}

Uint8List _encodePhoto(Uint8List rgba) {
  final pixels = im.Image.fromBytes(
      width: 400,
      height: 400,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
      order: im.ChannelOrder.rgba);
  for (final quality in [92, 86, 80, 72, 64, 55, 42]) {
    final jpeg = im.encodeJpg(pixels, quality: quality);
    if (jpeg.length <= 140000) return jpeg;
  }
  throw const ApiException(
      'This photo could not be compressed. Pick a different one.');
}

class _CropPhoto extends StatefulWidget {
  const _CropPhoto({required this.image, required this.photos});
  final ui.Image image;
  final ProfilePhoto photos;
  @override
  State<_CropPhoto> createState() => _CropPhotoState();
}

class _CropPhotoState extends State<_CropPhoto> {
  double _zoom = 1, _startZoom = 1;
  late Offset _centre = Offset(widget.image.width / 2, widget.image.height / 2);
  bool _busy = false;
  String? _error;
  Rect get _source =>
      squarePhotoCrop(widget.image.width, widget.image.height, _zoom, _centre);

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final recorder = ui.PictureRecorder(), canvas = Canvas(recorder);
      const output = Rect.fromLTWH(0, 0, 400, 400);
      canvas.drawColor(const Color(0xfff5fcf8), BlendMode.src);
      canvas.drawImageRect(widget.image, _source, output,
          Paint()..filterQuality = FilterQuality.high);
      final picture = recorder.endRecording();
      ui.Image? finalImage;
      late Uint8List rgba;
      try {
        finalImage = await picture.toImage(400, 400);
        final data =
            await finalImage.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null)
          throw const ApiException('The photo could not be prepared.');
        rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        finalImage?.dispose();
        picture.dispose();
      }
      final photo = await compute(_encodePhoto, rgba);
      await widget.photos.save(photo);
      if (mounted) {
        setState(() => _busy = false);
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted)
        setState(() => _error = e is ApiException
            ? e.message
            : 'Could not save the photo. Check your connection and try again.');
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_busy,
      child: NuPage(
          title: 'Crop profile photo',
          child: ListView(padding: const EdgeInsets.all(16), children: [
            const Text(
                'Drag to reposition and pinch or use the slider to zoom. The circle shows how others on your device will see your photo.'),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, limits) {
              final size = math.min(380.0, limits.maxWidth);
              return Center(
                  child: GestureDetector(
                      onScaleStart: _busy
                          ? null
                          : (_) {
                              _startZoom = _zoom;
                            },
                      onScaleUpdate: _busy
                          ? null
                          : (detail) => setState(() {
                                _zoom = (_startZoom * detail.scale)
                                    .clamp(1, 3)
                                    .toDouble();
                                _centre = _source.center -
                                    detail.focalPointDelta *
                                        (_source.width / size);
                                _centre = _source.center;
                              }),
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: CustomPaint(
                              painter: _CropPreview(widget.image, _source),
                              size: Size.square(size)))));
            }),
            Semantics(
                label: 'Photo zoom',
                child: Slider(
                    value: _zoom,
                    min: 1,
                    max: 3,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                              _zoom = value;
                              _centre = _source.center;
                            }))),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) AsyncError(_error!, _save),
            const SizedBox(height: 12),
            GlassAction(
                label: _busy ? 'Saving photo…' : 'Save photo',
                icon: Icons.check,
                onPressed: _busy ? null : _save),
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel')),
          ])));
}

class _CropPreview extends CustomPainter {
  const _CropPreview(this.image, this.source);
  final ui.Image image;
  final Rect source;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawColor(const Color(0xfff5fcf8), BlendMode.src);
    canvas.drawImageRect(
        image, source, bounds, Paint()..filterQuality = FilterQuality.high);
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds)
      ..addOval(bounds.deflate(2));
    canvas.drawPath(mask, Paint()..color = const Color(0xaa06291b));
    canvas.drawOval(
        bounds.deflate(2),
        Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(covariant _CropPreview old) =>
      old.source != source || old.image != image;
}
