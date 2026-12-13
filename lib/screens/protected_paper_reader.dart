import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../widgets/native_ui.dart';

class ProtectedPaperReader extends StatefulWidget {
  const ProtectedPaperReader({super.key, required this.api, required int paper, required this.title})
      : _paper = paper, _summaryPath = null;

  const ProtectedPaperReader.summary({super.key, required this.api, required String path, required this.title})
      : _paper = null, _summaryPath = path;

  final ApiClient api;
  final String title;
  final int? _paper;
  final String? _summaryPath;
  String get path => _summaryPath ?? '/premium-papers/$_paper';
  bool get secureWindowRequired => _paper != null;

  @override
  State<ProtectedPaperReader> createState() => _ProtectedPaperReaderState();
}

class _ProtectedPaperReaderState extends State<ProtectedPaperReader> with WidgetsBindingObserver {
  static const _window = MethodChannel('nounupdate/protected_reader');
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  late final int _account;
  bool _visible = true;
  int _page = 1;
  int _pages = 0;
  String _revision = '';
  late Future<Uint8List> _image;
  MemoryImage? _decoded;

  @override
  void initState() {
    super.initState();
    _account=widget.api.sessionGeneration;
    WidgetsBinding.instance.addObserver(this);
    _image = _open();
  }

  Future<Uint8List> _open() async {
    if (widget.secureWindowRequired) {
      if (!supported) throw const ApiException('Protected in-app reading is available on Android.');
      try {
        await _window.invokeMethod<void>('protect');
      } catch (_) {
        throw const ApiException('The protected reader needs the latest NOUN Update app.');
      }
    }
    final data=unpack(await widget.api.getJson('${widget.path}/read'));
    if (!mounted || _account!=widget.api.sessionGeneration) {
      throw const ApiException('Your account changed. Reopen your library.');
    }
    _pages=data['pages'] as int;
    _revision=data['revision'] as String;
    return widget.api.getProtectedPage(widget.path,_page,_revision);
  }

  void _turn(int page) {
    unawaited(_decoded?.evict() ?? Future<bool>.value(false));
    _decoded=null;
    setState(() {
      _page=page;
      _image=widget.api.getProtectedPage(widget.path,page,_revision);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() => _visible=state==AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_decoded?.evict() ?? Future<bool>.value(false));
    if (supported && widget.secureWindowRequired) {
      unawaited(_window.invokeMethod<void>('release').catchError((Object _) {}));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: widget.title,
    child: FutureBuilder<Uint8List>(future:_image,builder:(context,snapshot) {
      if (!_visible || _account!=widget.api.sessionGeneration) return const SizedBox.expand();
      if (snapshot.connectionState!=ConnectionState.done) return const Center(child:CircularProgressIndicator());
      if (!snapshot.hasData) {
        return Center(child:Padding(padding:const EdgeInsets.all(16),child:AsyncError(
          '${snapshot.error??'This page is unavailable.'}',() => setState(() => _image=_open()))));
      }
      final image=_decoded??=MemoryImage(snapshot.data!);
      return Column(children:[
        Expanded(child:InteractiveViewer(key:ValueKey(_page),maxScale:4,
          child:Center(child:Image(image:image,semanticLabel:'Page $_page of $_pages')))),
        SafeArea(top:false,child:Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
          IconButton(tooltip:'Previous page',onPressed:_page>1?()=>_turn(_page-1):null,icon:const Icon(Icons.chevron_left)),
          Text('Page $_page of $_pages'),
          IconButton(tooltip:'Next page',onPressed:_page<_pages?()=>_turn(_page+1):null,icon:const Icon(Icons.chevron_right)),
        ])),
      ]);
    }),
  );
}
