import 'dart:async';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/content_links.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import 'protected_paper_reader.dart';

class PremiumPapers extends StatefulWidget {
  const PremiumPapers({
    super.key,
    required this.api,
    required this.signedIn,
    required this.onSignIn,
    required this.onWallet,
    required this.onWalletChanged,
  });

  final ApiClient api;
  final bool signedIn;
  final Future<bool> Function() onSignIn;
  final VoidCallback onWallet;
  final Future<void> Function() onWalletChanged;

  @override
  State<PremiumPapers> createState() => _PremiumPapersState();
}

class _PremiumPapersState extends State<PremiumPapers> with WidgetsBindingObserver {
  bool get _supportsReader => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  late bool _signedIn = widget.signedIn;
  bool _purchases = false;
  bool _busy = false;
  bool _signingIn = false;
  bool _more = false;
  bool _enabled = true;
  bool _acting = false;
  bool _refreshOnReturn = false;
  String _query = '';
  String? _semester, _error;
  int _page = 1;
  List<String> _semesters = [];
  List<Map<String, dynamic>> _papers = [];
  Timer? _debounce;
  Completer<void>? _request;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_signedIn) unawaited(_load());
  }

  void _cancel() {
    _debounce?.cancel();
    _request?.complete();
    _request = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state==AppLifecycleState.resumed && _refreshOnReturn && _signedIn) {
      _refreshOnReturn=false;
      unawaited(_load());
    }
  }

  Future<void> _login() async {
    if (_signingIn) return;
    setState(() => _signingIn = true);
    try {
      final signedIn = await widget.onSignIn();
      if (mounted && signedIn) {
        setState(() => _signedIn = true);
        await _load();
      }
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _load({bool append = false}) async {
    _cancel();
    final request = Completer<void>();
    _request = request;
    final page = append ? _page + 1 : 1;
    final session = widget.api.sessionGeneration;
    setState(() {
      _busy = true;
      _error = null;
    });
    final path = Uri(
      path: _purchases
          ? '/premium-papers/purchases'
          : '/premium-papers/catalog',
      queryParameters: {
        'page': '$page',
        if (!_purchases && _semester != null) 'semester': _semester,
        if (!_purchases && _query.isNotEmpty) 'q': _query,
      },
    ).toString();
    try {
      final data = unpack(await widget.api.getSearchJson(path, request.future));
      if (!mounted || _request != request) return;
      if (session != widget.api.sessionGeneration) {
        throw const ApiException(
          'Sign in again to view your papers.',
          statusCode: 401,
        );
      }
      final semesters = data['semesters'];
      final rows = records(data['items']);
      setState(() {
        _enabled = data['enabled'] == true;
        _semesters = semesters is List
            ? semesters.whereType<String>().toList()
            : [];
        _semester = _semesters.contains(_semester)
            ? _semester
            : _semesters.firstOrNull;
        _papers = append ? [..._papers, ...rows] : rows;
        _page = page;
        _more = data['has_more'] == true;
      });
    } catch (e) {
      if (!mounted || _request != request) return;
      setState(() {
        if (e is ApiException &&
            (e.statusCode == 401 || e.code == 'SESSION_CHANGED')) {
          _signedIn = false;
          _papers = [];
        }
        _error = e is ApiException
            ? e.message
            : 'Premium Papers could not load.';
      });
    } finally {
      if (mounted && _request == request) {
        request.complete();
        _request = null;
        setState(() => _busy = false);
      }
    }
  }

  void _search(String input) {
    _cancel();
    setState(() {
      _query = input.trim();
      _papers = [];
      _busy = true;
      _more = false;
    });
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _select(bool purchases) {
    if (_purchases == purchases) return;
    setState(() {
      _purchases = purchases;
      _papers = [];
      _more = false;
    });
    unawaited(_load());
  }

  Future<void> _paperActions(Map<String, dynamic> paper, int id, String title) async {
    if (_acting) return;
    final price = paper['price_kobo'] as int?;
    final reading = _supportsReader && paper['view_ready'] == true;
    final buying = _supportsReader && paper['view_for_sale'] == true && price != null && price > 0;
    final download = paper['protected_ready'] == true;
    final pdfForSale = paper['pdf_for_sale'] == true && price != null && price > 0;
    final action = await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(sheet)=>SafeArea(
      child:Padding(padding:const EdgeInsets.fromLTRB(18,0,18,16),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(title,style:Theme.of(sheet).textTheme.titleLarge),
          if(reading) ListTile(leading:const Icon(Icons.menu_book_outlined),title:const Text('Read in app'),
            onTap:()=>Navigator.pop(sheet,'read')),
          if(buying) ListTile(leading:const Icon(Icons.account_balance_wallet_outlined),title:Text('Buy in-app reading · ${naira(price)}'),
            onTap:()=>Navigator.pop(sheet,'buy')),
          if(download) ListTile(leading:const Icon(Icons.download_outlined),title:const Text('Download your paid PDF'),
            onTap:()=>Navigator.pop(sheet,'download')),
          if(pdfForSale) ListTile(leading:const Icon(Icons.open_in_new),title:Text('Buy a downloadable PDF · ${naira(price)}'),
            subtitle:const Text('Complete the separate purchase on the website.'),onTap:()=>Navigator.pop(sheet,'website')),
          if(!reading&&!buying&&!download&&!pdfForSale)
            Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(_supportsReader
              ? 'This paper is temporarily unavailable.' : 'Protected in-app reading is available on Android.')),
        ],
      )),
    ));
    if (!mounted || action==null || _acting) return;
    if (action=='read') {
      await pushNu(context,ProtectedPaperReader(api:widget.api,paper:id,title:title));
      return;
    }
    if (action=='website') {
      final url=Uri.https('nounupdate.com','/premium-past-questions.php',{
        'semester':'${paper['semester']}','q':'${paper['course_code']}',
      });
      _refreshOnReturn=true;
      if (!await openContentLink(url) && mounted) {
        _refreshOnReturn=false;
        nuMessage(context,'Could not open the website checkout.');
      }
      return;
    }
    if (action=='buy') {
      final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
        title:Text('Read $title'),content:Text('Pay ${naira(price)} from your Central Wallet for in-app reading access.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Confirm payment'))],
      ));
      if (!mounted || confirmed!=true || _acting) return;
    }
    final session=widget.api.sessionGeneration;
    setState(()=>_acting=true);
    try {
      if (action=='download') {
        final bytes=await widget.api.getPdf('/premium-papers/$id/pdf');
        if (!mounted || session!=widget.api.sessionGeneration) return;
        final name=title.replaceAll(RegExp(r'[^A-Za-z0-9 _.-]'),'').trim();
        await FileSaver.instance.saveAs(name:name,bytes:bytes,fileExtension:'pdf',mimeType:MimeType.pdf);
      } else {
        await widget.api.postJson('/premium-papers/$id/buy',{'expected_price_kobo':price});
        await widget.onWalletChanged();
        if (!mounted || session!=widget.api.sessionGeneration) return;
        await _load();
        if (mounted && session==widget.api.sessionGeneration) {
          await pushNu(context,ProtectedPaperReader(api:widget.api,paper:id,title:title));
        }
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.code=='INSUFFICIENT_BALANCE') {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error.message),
          action:SnackBarAction(label:'Open wallet',onPressed:widget.onWallet)));
      } else {
        nuMessage(context,error.message);
      }
    } catch (_) {
      if (mounted) nuMessage(context,'The request could not be confirmed. Refresh your purchases before trying again.');
    } finally {
      if (mounted) setState(()=>_acting=false);
    }
  }

  Widget _buildPaper(Map<String, dynamic> paper) {
    final id = int.tryParse('${paper['id']}');
    final code = '${paper['course_code'] ?? ''}';
    final title = '${paper['title'] ?? code}';
    final price = paper['price_kobo'] as num?;
    final ready = _supportsReader && paper['view_ready'] == true;
    final status = ready ? 'Read in app' : paper['protected_ready']==true
        ? 'Paid PDF copy' : _supportsReader && paper['view_for_sale']==true && price!=null
        ? '${naira(price)} in-app reading' : paper['pdf_for_sale']==true ? 'PDF available for purchase' : 'Temporarily unavailable';
    return GlassRow(
      icon: ready ? Icons.lock_outline : Icons.description_outlined,
      title: title == code ? code : '$code · $title',
      subtitle: "${paper['semester']} POP · $status",
      onTap: id==null || id<1 || _acting ? null : () => _paperActions(paper,id,'$code ${paper['semester']} POP'),
    );
  }

  Widget _loading() => Semantics(
    label: 'Loading papers',
    child: Column(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: GlassSurface(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(height: 9, width: 118, color: nuTint(context)),
                  const SizedBox(height: 8),
                  Container(height: 8, width: 196, color: nuTint(context)),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Premium Past Questions',
    child: RefreshIndicator(
      onRefresh: () async {
        if (_signedIn) await _load();
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          if (!_signedIn)
            GlassSurface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sign in to browse verified POP papers and open your purchases.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _signingIn ? null : _login,
                    child: const Text('Sign in'),
                  ),
                ],
              ),
            )
          else if (!_enabled)
            const GlassHero(
              title: 'Coming Soon',
              subtitle: 'Browse verified POP papers and open protected copies from your account.',
              icon: Icons.description_outlined,
              compact: true,
            )
          else ...[
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Browse papers'),
                  selected: !_purchases,
                  onSelected: (_) => _select(false),
                ),
                ChoiceChip(
                  label: const Text('My purchases'),
                  selected: _purchases,
                  onSelected: (_) => _select(true),
                ),
              ],
            ),
            if (!_purchases) ...[
              const SizedBox(height: 7),
              TextFormField(
                initialValue: _query,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Course code or title',
                  prefixIcon: Icon(Icons.search),
                  counterText: '',
                ),
                onChanged: _search,
              ),
              if (_semesters.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _semester,
                  items: [
                    for (final value in _semesters)
                      DropdownMenuItem(value: value, child: Text(value)),
                  ],
                  onChanged: (value) {
                    if (value == null || value == _semester) return;
                    setState(() {
                      _semester = value;
                      _papers = [];
                      _more = false;
                    });
                    unawaited(_load());
                  },
                ),
              ],
            ],
            const SizedBox(height: 8),
            if (_busy && _papers.isEmpty) _loading(),
            if (_error != null) AsyncError(_error!, _load),
            if (!_busy && _error == null && _papers.isEmpty)
              NuPanel(
                child: Text(
                  _purchases
                      ? 'No purchased papers yet.'
                      : 'No verified papers match this search.',
                ),
              ),
            for (final paper in _papers) _buildPaper(paper),
            if (_more)
              TextButton(
                onPressed: _busy ? null : () => _load(append: true),
                child: const Text('Load more papers'),
              ),
          ],
        ],
      ),
    ),
  );
}
